import Foundation
import HTTPTypes
import Testing
import OpenAPIRuntime
import OpenAPIURLSession
@testable import PigAPI

// Real server answers decode through the generated types. Fixtures/README.md names the PigTV source of each file
// (the commit in Tools/server-contract.rev). A failure here means the spec and the server disagree: fix the spec in
// PigTV and regenerate, never the generated code.

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
                           "missing fixture \(name).json")
    return try Data(contentsOf: url)
}

private func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
    try JSONDecoder().decode(T.self, from: fixture(name))
}

@Suite("Server answers decode through PigAPI")
struct PigAPIDecodingTests {
    @Test func loginAnswer() throws {
        let login = try decode(Components.Schemas.LoginResponse.self, "auth-login-200")
        #expect(!login.token.isEmpty)
        #expect(login.user.id == 1)
    }

    @Test func authMe() throws {
        let data = try fixture("auth-me")
        let me = try JSONDecoder().decode(Operations.GetAuthMe.Output.Ok.Body.JsonPayload.self, from: data)
        #expect(me.id == 1)
    }

    @Test func favouritesWithMeasuredChannelOfUnknownFrameRate() throws {
        let channels = try decode([Components.Schemas.Channel].self, "library-favourites-200")
        #expect(channels.count == 1)
        #expect(channels[0].measured?.fps == nil)
    }

    @Test func emptyFavourites() throws {
        #expect(try decode([Components.Schemas.Channel].self, "library-favourites-empty").isEmpty)
    }

    @Test func guidePage() throws {
        let page = try decode(Components.Schemas.GuidePage.self, "library-guide")
        let channels = try #require(page.channels)
        #expect(channels.count == 3)
        #expect(channels[0].value1.number == 1)
        #expect(channels.map { $0.value2.programmes?.count } == [0, 2, 1])
    }

    @Test func guidePageWithUnnumberedChannel() throws {
        let page = try decode(Components.Schemas.GuidePage.self, "library-guide-unnumbered")
        let channel = try #require(page.channels?.first)
        #expect(channel.value1.number == nil)
        #expect(channel.value1.stableId == nil)
    }

    @Test func resolveTranscode() throws {
        let decision = try decode(Components.Schemas.PlaybackDecision.self, "playback-resolve-200")
        #expect(!decision.url.isEmpty)
        #expect(decision.info?.video == "h264")
        #expect(decision.info?.height == 360)
        #expect(decision.provider?.id == 1)
        #expect(decision.provider?.name == "FakeTV")
    }

    @Test func resolveDirect() throws {
        // info is JSON null in this answer and provider is absent: both decode as nil.
        let decision = try decode(Components.Schemas.PlaybackDecision.self, "playback-resolve-200-direct")
        #expect(decision.sessionId == nil)
        #expect(decision.info == nil)
        #expect(decision.provider == nil)
    }

    @Test func sportPageCounts() throws {
        let f1 = try decode(Components.Schemas.F1Page.self, "sports-page-f1")
        #expect(f1.counts?.toCome == 1)
        let nfl = try decode(Components.Schemas.NFLPage.self, "sports-page-nfl")
        #expect(nfl.counts?.finished == 1)
        #expect(nfl.counts?.toCome == 13)
    }

    @Test func pendingRecordingPromptNullBody() throws {
        // GET /api/playback/conflict answers JSON null when no prompt is pending, but the generated 200 body is a
        // non-optional RecordingPrompt. Kept as a known issue until the generated client can decode that answer.
        withKnownIssue("a null root body does not decode into the generated RecordingPrompt") {
            _ = try JSONDecoder().decode(Components.Schemas.RecordingPrompt.self, from: Data("null".utf8))
        }
    }

    @Test func resolveViewerConflict() throws {
        let conflict = try decode(Components.Schemas.ResolveConflict.self, "playback-resolve-409")
        #expect(conflict.conflict.streamId != nil)
    }

    @Test func resolveRecordingConflict() throws {
        let conflict = try decode(Components.Schemas.ResolveConflict.self, "playback-resolve-409-recording")
        #expect(conflict.conflict.endsAt == 1766300400.5)
    }

    @Test func recordingsList() throws {
        #expect(!(try decode([Components.Schemas.Recording].self, "recordings")).isEmpty)
    }

    @Test func sportsPreferences() throws {
        _ = try decode(Components.Schemas.SportPagePreferences.self, "sports-pages-preferences")
    }
}

/// Answers every request with one stored server answer: the status and Content-Type the server sends.
private struct FixtureTransport: ClientTransport {
    let status: Int
    let name: String

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String)
        async throws -> (HTTPResponse, HTTPBody?) {
        var fields = HTTPFields()
        fields[.contentType] = "application/json; charset=utf-8"
        return (HTTPResponse(status: .init(code: status), headerFields: fields), HTTPBody(try fixture(name)))
    }
}

private func client(_ status: Int, _ name: String) throws -> Client {
    Client(serverURL: try #require(URL(string: "http://localhost")),
           transport: FixtureTransport(status: status, name: name))
}

@Suite("Server answers come back as the generated operations' typed outputs")
struct PigAPIOperationTests {
    @Test func resolveOkIsATypedDecision() async throws {
        let output = try await client(200, "playback-resolve-200").postPlaybackResolve(body: .json(.init(force: false)))
        let decision = try output.ok.body.json
        #expect(decision.provider?.name == "FakeTV")
    }

    @Test func resolveViewerConflictIsTyped409() async throws {
        let output = try await client(409, "playback-resolve-409").postPlaybackResolve(body: .json(.init()))
        let conflict = try output.conflict.body.json
        #expect(conflict.conflict._type == "viewer-in-progress")
    }

    @Test func resolveRecordingConflictIsTyped409() async throws {
        let output = try await client(409, "playback-resolve-409-recording").postPlaybackResolve(body: .json(.init()))
        let conflict = try output.conflict.body.json
        #expect(conflict.conflict._type == "recording-in-progress")
        #expect(conflict.conflict.channelName == "Seven")
    }

    @Test func guidePage() async throws {
        let output = try await client(200, "library-guide").getLibraryGuide(query: .init(limit: 25))
        #expect(try output.ok.body.json.channels?.count == 3)
    }

    @Test func recordings() async throws {
        let output = try await client(200, "recordings").getRecordings()
        #expect(!(try output.ok.body.json).isEmpty)
    }
}

@Suite("The generated client has the Apple calls")
struct PigAPIClientShapeTests {
    // Compiles only while each operation exists on the generated client; nothing is sent.
    @Test func operationsExist() throws {
        let client = Client(serverURL: try #require(URL(string: "http://localhost")), transport: URLSessionTransport())
        let api: any APIProtocol = client
        _ = api.postAuthLogin
        _ = api.getAuthMe
        _ = api.getLibraryGuide
        _ = api.getLibraryFavourites
        _ = api.postPlaybackResolve
        _ = api.getRecordings
        _ = api.getSportsPagesPreferences
    }
}
