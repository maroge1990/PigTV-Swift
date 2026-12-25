import XCTest
@testable import RecordingsCore
@testable import PigBase
@testable import PigState

/// maroge1990/PigTV#681: the record page as Change recording, opened from a booking.
final class ChangeFromBookingTests: XCTestCase {
    private func booking(_ extra: [String: Any] = [:]) throws -> ScheduledRecording {
        var json: [String: Any] = ["id": 9, "title": "Gruen", "channel_name": "ABC TV", "program_start": 4_000_000_000_000.0,
                                   "program_end": 4_000_003_600_000.0, "status": "scheduled", "source_id": 1,
                                   "channel_item_id": "77", "post_buffer_min": 8]
        for (key, value) in extra { json[key] = value }
        return try JSONDecoder().decode(ScheduledRecording.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @MainActor
    private func model() throws -> BrowseModel {
        BrowseModel(client: APIClient(address: try ServerAddress("http://tv.local:3000"), token: "t"))
    }

    /// The page opens bound to the booking, on its channel and times, and may save it though the guide lists nothing there.
    @MainActor
    func testTheBookingOpensItsOwnChangeRecordingPage() throws {
        let browse = try model(), item = try booking()
        browse.schedules = [item]
        let request = try XCTUnwrap(browse.changeRequest(for: item))
        XCTAssertEqual(request.schedule?.id, 9)
        XCTAssertEqual(request.airings.map(\.channel.rawID), ["77"])
        XCTAssertEqual(request.airings.first?.programme.startTime, item.program_start)
        XCTAssertTrue(browse.stillBinds(item, request))
        browse.schedules = []
        XCTAssertFalse(browse.stillBinds(item, request), "gone from the list")
    }

    /// Nothing to change: finished, being cancelled, waiting for its channel, or a channel the server does not identify.
    @MainActor
    func testABookingWithNothingToChangeOpensNoPage() throws {
        let browse = try model()
        for extra in [["status": "completed"], ["status": "cancelling"], ["status": ScheduledRecording.waitingForChannelStatus],
                      ["channel_item_id": ""]] as [[String: Any]] {
            let item = try booking(extra)
            browse.schedules = [item]
            XCTAssertNil(browse.changeRequest(for: item), "\(extra)")
        }
    }

    /// maroge1990/PigTV#363: a booking that goes while its pop-up closes is said, not dropped. Fails on the old code,
    /// which returned with nothing.
    @MainActor
    func testABookingThatHasGoneSaysWhy() throws {
        let browse = try model(), item = try booking()
        browse.schedules = [item]
        XCTAssertNotNil(browse.changeRequestOrSay(id: item.id))
        XCTAssertNil(browse.actionError)
        browse.schedules = []
        XCTAssertNil(browse.changeRequestOrSay(id: item.id))
        XCTAssertEqual(browse.actionError, RecordPlan.goneText)
    }
}
