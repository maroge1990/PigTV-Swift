import Foundation
import XCTest
@testable import PigBase
@testable import SportUI

/// 1.12.0 (Codex V1, R2 #8): the Watch/Resume card's choice (`watchAskPopUp`) is kept for after the card's close and
/// played at its dismissal; a play started from outside (`pigCloseCovers`) while the close plays drops it. Driven here
/// through the TV cover's flow (`PigPopUpMotion.CoverFlow`, as `PigPopUpTVCover` runs it) and the real notification.
/// Before, the choice was view state cleared by a source-checked closure only (no test drove it through the dismissal).
@MainActor
final class PigPopUpDeferredChoiceTests: XCTestCase {
    typealias Resume = (recording: Int, resumeAt: Double?)

    /// The card for recording `id` is up; the viewer presses Resume (the choice is kept, the request set back, the
    /// close plays). `outsidePlay`: the notification arrives while it plays. Then the close ends and SwiftUI reports the
    /// cover gone: what the dismissal (`afterClose`) plays.
    private func resume(_ id: Int, at position: Double, outsidePlay: Bool) -> [Resume] {
        let chosen = PigPopUpDeferredChoice<Resume>()
        var flow = PigPopUpMotion.CoverFlow()
        XCTAssertEqual(flow.request(AnyHashable(id)), [.present(AnyHashable(id))], "the card opens")
        chosen.choose((recording: id, resumeAt: position))
        XCTAssertEqual(flow.request(nil), [.playClose(AnyHashable(id))], "Resume lets the card go: its close plays")
        if outsidePlay {
            NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        }
        XCTAssertEqual(flow.closePlayed(AnyHashable(id)), [.remove(AnyHashable(id))], "the close has played")
        var played: [Resume] = []
        for effect in flow.coverGone(AnyHashable(id)) where effect == .dismissed(AnyHashable(id)) {
            if let choice = chosen.take() { played.append(choice) }
        }
        XCTAssertNil(chosen.take(), "taken once")
        return played
    }

    func testTheChoicePlaysOnceAtTheDismissal() {
        let played = resume(7, at: 1_234, outsidePlay: false)
        XCTAssertEqual(played.count, 1)
        XCTAssertEqual(played.first?.recording, 7)
        XCTAssertEqual(played.first?.resumeAt, 1_234)
    }

    func testAnOutsidePlayDuringTheCloseDropsTheChoice() {
        XCTAssertTrue(resume(7, at: 1_234, outsidePlay: true).isEmpty, "nothing plays over the outside play")
    }

    /// An outside play before any choice changes nothing; a choice made after it is kept.
    func testAnOutsidePlayDropsOnlyTheChoiceMadeBeforeIt() {
        let chosen = PigPopUpDeferredChoice<Resume>()
        NotificationCenter.default.post(name: .pigCloseCovers, object: nil)
        chosen.choose((recording: 3, resumeAt: nil))
        XCTAssertEqual(chosen.take()?.recording, 3, "Start again, chosen after it, still plays")
    }
}
