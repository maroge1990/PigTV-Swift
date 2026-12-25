import XCTest
@testable import PigBase
@testable import SportCore

/// The Sport home's server, whose preferences answer can be delayed, and whose games change
/// between loads (`moved`: the last one is gone).
private final class SportPageSpoilerRoutes: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var spoilerFree = false
    nonisolated(unsafe) static var preferencesDelay: TimeInterval = 0
    nonisolated(unsafe) static var moved = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    static func answer() -> Data {
        guard let data = try? Fixture.data("sport-front-0381.json"),
              var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return Data("{}".utf8) }
        if moved { json["games"] = Array((json["games"] as? [Any] ?? []).dropLast()) }
        return (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
    }

    override func startLoading() {
        let path = request.url?.path ?? ""
        let preferences = path.hasSuffix("sports/pages/preferences")
        let body = preferences ? Data(#"{"spoilerFree":\#(Self.spoilerFree),"following":{"F1":null,"NFL":"GB"}}"#.utf8)
            : path.hasSuffix("sports/front") ? Self.answer() : Data("{}".utf8)
        let send = { [self] in
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        if preferences && Self.preferencesDelay > 0 { DispatchQueue.global().asyncAfter(deadline: .now() + Self.preferencesDelay, execute: send) } else { send() }
    }
    override func stopLoading() {}
}

// Apple 90 (Codex round 1, high): spoiler-free switched on at another device must hide the scores before any new answer is
// drawn. A failed preferences read and a page opened again are SportSpoilerFailClosedTests'.
@MainActor
final class SportPageSpoilerTests: XCTestCase {
    func testNewScoresAreNeverDrawnBeforeASlowSpoilerFreeAnswer() async throws {
        SportPageSpoilerRoutes.spoilerFree = false
        SportPageSpoilerRoutes.preferencesDelay = 0
        SportPageSpoilerRoutes.moved = false
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SportPageSpoilerRoutes.self]
        let client = APIClient(address: try ServerAddress("https://fixture.invalid"), token: "fixture", session: URLSession(configuration: configuration))
        let front = SportFrontModel(client: client), prefs = HideScoresModel(client: client)
        await front.refresh(preferences: prefs)
        XCTAssertFalse(prefs.hidesSpoilers)
        SportPageSpoilerRoutes.spoilerFree = true
        SportPageSpoilerRoutes.preferencesDelay = 1.5
        SportPageSpoilerRoutes.moved = true
        let first = try XCTUnwrap(front.front)
        var drawnUnredacted: [Bool] = []
        // As a screen draws it: after each change, the answer shown and whether its scores are hidden.
        let watch = Invalidations(observing: [front]) { _ = front.front }
        watch.afterEachChange = { if front.front != first { drawnUnredacted.append(!prefs.hidesSpoilers) } }
        defer { watch.stop() }
        await front.refresh(preferences: prefs)
        XCTAssertNotEqual(front.front, first)
        try await Task.sleep(for: .milliseconds(50)) // the last change's own check
        XCTAssertEqual(Set(drawnUnredacted), [false], "the new answer is published only once spoiler-free has answered")
    }
}
