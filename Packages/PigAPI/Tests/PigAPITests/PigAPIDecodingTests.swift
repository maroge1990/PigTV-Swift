import Foundation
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
        #expect(!channels.isEmpty)
        #expect(channels[0].value1.number == 1)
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
    }

    @Test func resolveDirect() throws {
        let decision = try decode(Components.Schemas.PlaybackDecision.self, "playback-resolve-200-direct")
        #expect(decision.sessionId == nil)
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
