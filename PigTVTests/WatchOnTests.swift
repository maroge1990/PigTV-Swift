import XCTest
@testable import PigBase
@testable import SportCore
@testable import SportUI

/// #257 (Mark, 8 Nov): a live event carried by several channels offers "Watch on… (N channels)" in the long-press menu,
/// so the channel is chosen before the player opens. Before, only Record on let you choose another channel.
final class WatchOnTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_794_157_200) // 8 Nov 2026 17:00 UTC
    private var ms: Double { now.timeIntervalSince1970 * 1000 }

    private func channel(_ id: String, _ name: String, stable: String? = nil, quality: SportQuality? = .hd) -> SportEventChannel {
        var c = SportEventChannel(sourceId: 1, rawID: id, stableId: stable, name: name)
        c.quality = quality
        return c
    }
    private func race(channels: [SportEventChannel], replay: Bool = false) -> SportEvent {
        var e = SportEvent(id: "f1-race", title: "Sao Paulo Grand Prix", league: "F1", startTime: ms - 600_000,
                           endTime: ms + 7_200_000, channels: channels)
        if replay { e.kind = .replay }
        return e
    }
    private var programme: GuideProgramme {
        GuideProgramme(title: "Live Sao Paulo F1 Grand Prix", description: nil, startTime: ms - 300_000, endTime: ms + 7_000_000)
    }

    func testALiveEventOnSeveralChannelsIsFoundFromAnyOfThem() {
        let event = race(channels: [channel("pos_1", "Sky Sports F1", quality: .uhd), channel("pos_2", "Fox Sports 506"),
                                    channel("pos_3", "Kayo 1", stable: "kayo1")])
        XCTAssertEqual(WatchOn.event(in: [event], sourceId: 1, rawID: "pos_2", stableId: nil, programme: programme, now: now)?.id, "f1-race")
        XCTAssertEqual(WatchOn.event(in: [event], sourceId: 1, rawID: "renumbered", stableId: "kayo1", programme: programme, now: now)?.id,
                       "f1-race", "by stable id when the position moved")
        XCTAssertNil(WatchOn.event(in: [event], sourceId: 1, rawID: "pos_9", stableId: nil, programme: programme, now: now), "another channel")
        XCTAssertNil(WatchOn.event(in: [event], sourceId: 1, rawID: "pos_2", stableId: nil, programme: programme,
                                   now: now.addingTimeInterval(-3600)), "not on yet")
        XCTAssertNil(WatchOn.event(in: [race(channels: [channel("pos_2", "Fox Sports 506")])], sourceId: 1, rawID: "pos_2",
                                   stableId: nil, programme: programme, now: now), "one channel: nothing to choose")
        XCTAssertNil(WatchOn.event(in: [race(channels: [channel("pos_1", "A"), channel("pos_2", "B")], replay: true)], sourceId: 1,
                                   rawID: "pos_2", stableId: nil, programme: programme, now: now), "never a replay")
    }

    /// 1.12.0 Codex R1 #11 (S17): the Guide's Watch on choices are the shared Quality rows: the quality first, the
    /// channel's name under it, no number, and only channels airing it now. Before, each read "Sky Sports F1 · UHD"
    /// (the name, then the server's raw code).
    func testTheChoicesReadQualityFirstWithTheChannelUnder() {
        var measured = channel("pos_1", "Sky Sports F1", quality: .uhd)
        measured.measured = MeasuredQuality(label: .uhd, fps: 50)
        var numbered = channel("pos_2", "Fox Sports 506", quality: .fhd)
        numbered.number = 506
        var ended = channel("pos_4", "Viaplay", quality: .hd)
        ended.startTime = ms - 7_200_000
        ended.endTime = ms - 60_000
        let event = race(channels: [measured, numbered, channel("pos_3", "Kayo 1", quality: nil), ended])
        let choices = WatchOn.choices(event, now: now)
        XCTAssertEqual(choices.map(\.channel.rawID), ["pos_1", "pos_2", "pos_3"], "best first, only those on air")
        XCTAssertEqual(choices.map(\.title), ["4K · 50 fps", "HD 1080", "Quality unknown"])
        XCTAssertEqual(choices.map(\.detail), ["Sky Sports F1", "Fox Sports 506", "Kayo 1"], "the name alone: no number")
        XCTAssertEqual([choices[1].title, choices[1].detail], ["HD 1080", "Fox Sports 506"],
                       "the row's two lines, in order: the quality over the channel's name")
        XCTAssertEqual(choices[1].title, FeedQualityLabel.lines(measured: nil, server: .fhd, channelName: "Fox Sports 506").title,
                       "the shared label's words")
    }

    func testTheMenuOffersWatchOnOnlyWithAChoice() {
        var subject = ProgrammeMenuSubject(channelName: "Fox Sports 506", programme: programme)
        XCTAssertFalse(ProgrammeMenu.items(subject, now: now).contains { $0.id == "watchOn" })
        subject.watchOnChannels = 3
        let items = ProgrammeMenu.items(subject, now: now)
        let watch = items.first { $0.id == "watchOn" }
        XCTAssertEqual(watch?.title, "Watch on… (3 channels)")
        XCTAssertEqual(watch?.isRecordSection, false)
        XCTAssertLessThan(items.firstIndex { $0.id == "watchOn" }!, items.firstIndex { $0.id == "details" }!, "first after RECORD")
    }

    /// 185 Codex round 1 (high): a channel whose airing has ended, or not begun, is never offered or played.
    func testOnlyChannelsAiringItNowAreOfferedAndPlayed() {
        var ended = channel("pos_2", "Fox Sports 506"); ended.startTime = ms - 7_200_000; ended.endTime = ms - 60_000
        var later = channel("pos_3", "Kayo 1"); later.startTime = ms + 3_600_000; later.endTime = ms + 9_000_000
        let event = race(channels: [channel("pos_1", "Sky Sports F1"), ended, later, channel("pos_4", "Viaplay")])
        XCTAssertEqual(WatchOn.onAir(event, now: now).channels.map(\.rawID), ["pos_1", "pos_4"])
        XCTAssertNil(WatchOn.play(event, on: ended, now: now), "ended meanwhile: nothing plays")
        XCTAssertEqual(WatchOn.play(event, on: event.channels[3], now: now)?.channels.map(\.rawID), ["pos_1", "pos_4"], "the zap list too")
        let two = race(channels: [channel("pos_1", "Sky Sports F1"), ended])
        XCTAssertNil(WatchOn.event(in: [two], sourceId: 1, rawID: "pos_1", stableId: nil, programme: programme, now: now),
                     "only one channel on air: nothing to choose")
    }

    /// 185 Codex round 1 (medium): after a renumbering, a cached event's position can be another channel's.
    func testAReusedPositionWithAnotherStableIdIsNotTheEvent() {
        let event = race(channels: [channel("pos_1", "Sky Sports F1", stable: "skyf1"), channel("pos_2", "Fox Sports 506", stable: "fox506")])
        XCTAssertNil(WatchOn.event(in: [event], sourceId: 1, rawID: "pos_2", stableId: "hbo", programme: programme, now: now))
        XCTAssertNotNil(WatchOn.event(in: [event], sourceId: 1, rawID: "pos_9", stableId: "fox506", programme: programme, now: now))
    }

    /// 1.12.0 (Codex R1 #11 follow-up, S17): the Guide's Watch on is a pop-up card of the ✓-list rows, each two text views
    /// (the quality, then the channel's name in the secondary colour), checked again at the press (`WatchOn.play`). Before,
    /// a system confirmation dialog drew each choice as one "quality\nchannel" string.
    func testWatchOnIsACardOfTwoLineRowsNotADialogOfJoinedLabels() throws {
        let guide = try SourceFiles.text("GuideView.swift")
        XCTAssertFalse(guide.contains(".confirmationDialog(\"Watch on\""), "no system dialog for Watch on")
        XCTAssertTrue(guide.contains(".pigPopUp(item: $watchOn"), "the Guide's Watch on opens the pop-up card")
        XCTAssertTrue(guide.contains("GuideWatchOnCard(event: event, choices: WatchOn.choices(event, now: Date())"))
        XCTAssertTrue(guide.contains("if let current = WatchOn.play(event, on: choice.channel, now: Date())"),
                      "the choice is checked again at the press")
        // 1.12.0 Codex V1 (R1 #11): and again once the card has gone, the feed tuned only inside its airing.
        XCTAssertTrue(guide.contains("app.playWatchOn(chosen.event, channel: chosen.channel)"),
                      "the play after the close goes through playWatchOn")
        XCTAssertFalse(guide.contains("app.playSportEvent(chosen.event"), "never a named play with no airing check")
        let card = try SourceFiles.text("GuideWatchOnCard.swift")
        XCTAssertTrue(card.contains("Text(choice.title)"), "the quality is its own text")
        XCTAssertTrue(card.contains("Text(choice.detail).font(Metrics.note).foregroundStyle(Color.pigSecondary)"),
                      "the channel's name under it, in the secondary colour")
        let models = try SourceFiles.text("SportModels.swift")
        let choice = try XCTUnwrap(models.range(of: "struct Choice: Equatable, Sendable, Identifiable {"))
        XCTAssertFalse(String(models[choice.upperBound...].prefix(400)).contains("\\n"), "no newline-joined label on a choice")
        // No confirmation dialog anywhere draws a newline-joined label (the system draws one line per button).
        var joined: [String] = []
        for name in try SourceFiles.swiftFiles() {
            let text = try SourceFiles.text(name)
            var rest = text[...]
            while let hit = rest.range(of: ".confirmationDialog(") {
                let dialog = String(rest[hit.lowerBound...].prefix(800))
                if dialog.contains("\\n") || dialog.range(of: #"Button\(\w+\.label\)"#, options: .regularExpression) != nil {
                    joined.append(name)
                }
                rest = text[hit.upperBound...]
            }
        }
        XCTAssertEqual(joined, [], "a confirmation dialog given a newline-joined label")
    }

    /// 1.12.0 Codex V2: a Watch on list long enough to scroll keeps its viewport's clipping, so a row scrolled out of
    /// view never draws over the card's title or the touch Cancel; the rows get the focus lift's room inside the viewport
    /// instead. Before, `.scrollClipDisabled()` let the whole list paint outside its viewport.
    func testALongWatchOnListScrollsInsideItsViewport() throws {
        let card = try SourceFiles.text("GuideWatchOnCard.swift")
        XCTAssertFalse(card.contains(".scrollClipDisabled("), "the scrolling list is clipped to its viewport")
        XCTAssertTrue(card.contains("ScrollView { feeds.padding(Metrics.liftRoom) }"),
                      "the rows keep the focus lift's room inside the viewport")
        XCTAssertTrue(card.contains(".padding(-Metrics.liftRoom)"), "and the viewport reaches into the card's padding by as much")
    }
}
