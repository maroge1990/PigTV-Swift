import XCTest
@testable import PigBase
@testable import SportCore

final class F1CircuitInfoTests: XCTestCase {
    func testTheCircuitInfoDecodesTheDarkMap() throws {
        let info = try JSONDecoder().decode(F1CircuitInfo.self, from: Data(#"{"map":"/api/logo/m?size=3840","mapDark":"/api/logo/md?size=3840"}"#.utf8))
        XCTAssertEqual(info.mapDark, "/api/logo/md?size=3840")
        XCTAssertNil(try JSONDecoder().decode(F1CircuitInfo.self, from: Data(#"{"map":"/api/logo/m","mapDark":""}"#.utf8)).mapDark)
    }
}
