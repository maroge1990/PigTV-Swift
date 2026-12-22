import XCTest
@testable import PigBase
@testable import SportCore

/// D-85 P2, P3 (rules 13, 14, 41; S1; N7): the shared rose recording mark and red live marker. Before build 462 neither
/// type existed and every recording mark outside Sport was `pigDanger`.
final class RecordingMarkTests: XCTestCase {
    func testEachStateDrawsItsShapeInRose() {
        XCTAssertEqual(PigRecordingState.willRecord.shape, .ring)
        XCTAssertEqual(PigRecordingState.recording.shape, .dot)
        XCTAssertEqual(PigRecordingState.recorded.shape, .dot)
        XCTAssertEqual(PigRecordingState.partlyWatched.shape, .half)
        XCTAssertEqual(PigRecordingState.colourRole(overVideo: false), "pigAccent")
        XCTAssertEqual(PigRecordingState.colourRole(overVideo: true), "pigMediaAccent")
        XCTAssertEqual(PigRecordingState.allCases.map(\.words), ["Set to record", "Recording", "Recorded", "Partly watched"])
        XCTAssertEqual(PigRecordingMarkMetrics.tileMark, 12)
        XCTAssertEqual(PigRecordingMarkMetrics.tileDisc, 22)
        // 1.11.1 (R2.4): the iPad banner's own pair (before, every tile drew the 22 pt disc).
        XCTAssertEqual(PigRecordingMarkMetrics.padBannerDisc, 16)
        XCTAssertEqual(PigRecordingMarkMetrics.padBannerMark, 7)
    }

    func testTheMarkFileDrawsNoRed() throws {
        let text = try SourceFiles.text("PigRecordingMark.swift")
        let mark = try XCTUnwrap(text.range(of: "struct PigRecordingMark: View"))
        let end = try XCTUnwrap(text.range(of: "struct PigHalfDisc", range: mark.upperBound..<text.endIndex))
        XCTAssertFalse(text[mark.upperBound..<end.lowerBound].contains("pigDanger"), "a recording mark is never red")
    }

    func testLiveIsRedOnlyOnceOnAir() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(PigLiveLabelMetrics.onAir(start: now.addingTimeInterval(-60), now: now))
        XCTAssertFalse(PigLiveLabelMetrics.onAir(start: now.addingTimeInterval(60), now: now), "N7: not started yet")
        XCTAssertTrue(PigLiveLabelMetrics.onAir(start: nil, now: now))
    }
}
