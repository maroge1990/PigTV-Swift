import XCTest
@testable import GuideCore
@testable import PigBase
@testable import PigShared
@testable import PigState
@testable import RecordingsCore
@testable import SearchCore
@testable import SearchUI

/// #646 and #479: what the app holds about a channel is its position in the provider's list and, from a current server, the
/// channel's own identity. After the provider reorders its list the position is another channel's, so everything that names
/// a channel (Play, a warm-up, a favourite, a recording, a series rule, a Top Shelf card) names its identity too, and the
/// app looks channels up by it. Before, a Top Shelf card or a stale page could play or record the wrong channel.
@MainActor
final class ChannelIdentityTests: XCTestCase {
    private func row(_ position: Int, _ stable: String?, source: Int = 1) -> GuideChannel {
        let now = Date().timeIntervalSince1970 * 1000
        return GuideChannel(rawID: "pos_\(position)", sourceId: source, name: stable.map { "Channel \($0)" } ?? "Position \(position)",
                            logo: nil, category: nil,
                            programmes: [GuideProgramme(title: "On \(stable ?? "p\(position)")", description: nil,
                                                        startTime: now - 600_000, endTime: now + 3_000_000)],
                            stableId: stable)
    }

    private func channel(_ position: Int, _ stable: String?) -> Channel {
        Channel(rawID: "pos_\(position)", sourceId: 1, name: "Channel", logo: nil, category: nil, now: nil, next: nil, stableId: stable)
    }

    private func signedIn(_ guide: [GuideChannel],
                          answers: @escaping @Sendable (LocalHTTPServer.Request) -> LocalHTTPServer.Response? = { _ in nil })
        throws -> (AppModel, BrowseModel, FakePigTVServer) {
        let server = try FakePigTVServer(routes: .init(answer: answers))
        let app = AppModel()
        app.injectHomeFixture()
        let client = try server.client()
        let browse = BrowseModel(client: client, accountID: 1)
        browse.publishesTopShelf = false
        browse.guide = guide
        app.configureClientForTesting(client, browse: browse)
        return (app, browse, server)
    }

    private func json(_ body: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
    }

    // MARK: Comparing

    func testAChannelIsItselfByIdentityWhenBothHaveOne() {
        XCTAssertTrue(channel(3, "a").isSame(as: channel(9, "a")), "moved")
        XCTAssertFalse(channel(3, "a").isSame(as: channel(3, "b")), "another channel has its position")
        XCTAssertTrue(channel(3, nil).isSame(as: channel(3, "b")), "one without an identity: by position, as before")
        XCTAssertFalse(channel(3, "a").isSameListing(as: channel(9, "a")), "the same channel, listed twice")
        XCTAssertFalse(channel(3, "a").isSameListing(as: channel(3, "b")))
        XCTAssertTrue(channel(3, "a").isSameListing(as: channel(3, "a")))
    }

    // MARK: What is sent

    func testEveryRequestNamesTheIdentityOnlyWhenKnown() throws {
        XCTAssertEqual(try json(ResolveBody(sourceId: 1, channelId: "pos_3", capabilities: [:], stableId: "a"))["stableId"] as? String, "a")
        XCTAssertEqual(try json(FavouriteBody(sourceId: 1, itemId: "pos_3", stableId: "a"))["stableId"] as? String, "a")
        XCTAssertFalse(try json(ResolveBody(sourceId: 1, channelId: "pos_3", capabilities: [:])).keys.contains("stableId"))
        XCTAssertFalse(try json(FavouriteBody(sourceId: 1, itemId: "pos_3")).keys.contains("stableId"))
        XCTAssertFalse(try json(RuleBody(kind: "sport", match: "AFL")).keys.contains("stableId"))
    }

    func testPlayAndAFavouriteNameTheChannelItself() async throws {
        let (app, browse, server) = try signedIn([row(0, "a"), row(1, "b")]) { request in
            request.path == "/api/favorites" ? .json(#"{"success":true}"#) : nil
        }
        defer { server.http.stop() }
        app.beginPlayback(browse.asChannel(browse.guide[1]))
        let playback = try XCTUnwrap(app.playback)
        playback.start() // what the player screen does as it appears
        for _ in 0..<500 where server.resolveBodies().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(server.resolveBodies().first?["stableId"] as? String, "b")
        await app.endPlayback(playback)
        _ = await browse.setFavourite(browse.asChannel(browse.guide[1]), true)
        let sent = try XCTUnwrap(server.http.requests(path: "/api/favorites", method: "POST").first)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])?["stableId"] as? String, "b")
    }

    func testARecordingNamesTheChannelItselfAndSaysWhenItIsGone() async throws {
        let (_, browse, server) = try signedIn([row(0, "a")]) { request in
            guard request.path == "/api/recordings/schedule", request.method == "POST" else { return nil }
            return .json(#"{"error":"Channel a is no longer in the channel list, so it can't be recorded.","code":"channel_gone"}"#, status: 409)
        }
        defer { server.http.stop() }
        let channel = browse.guide[0]
        let made = await browse.schedule(channel: channel, programme: channel.programmes[0], before: nil, after: nil)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.channelGoneText)
        let sent = try XCTUnwrap(server.http.requests(path: "/api/recordings/schedule", method: "POST").first)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])?["stableId"] as? String, "a")
    }

    func testASeriesRuleSaysWhyItWasNotMade() async throws {
        let answer = Locked(LocalHTTPServer.Response.json(#"{"error":"that channel is not in the playlist"}"#, status: 400))
        let (_, browse, server) = try signedIn([row(0, "a")]) { request in
            request.path == "/api/recordings/rules" && request.method == "POST" ? answer.value : nil
        }
        defer { server.http.stop() }
        let body = RuleBody(kind: "series", match: "News", sourceId: 1, channelId: "pos_0", channelName: "Channel a", newOnly: true, stableId: "a")
        var made = await browse.addRule(body)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.channelGoneText)
        answer.value = .json(#"{"error":"The channel list is being updated."}"#, status: 503)
        made = await browse.addRule(body)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.listUpdatingText)
        answer.value = .json(#"{"error":"match is required"}"#, status: 400)
        made = await browse.addRule(body)
        XCTAssertFalse(made)
        XCTAssertEqual(browse.actionError, PageWords.ruleAddFailed, "a developer's text is never shown")
        let sent = try XCTUnwrap(server.http.requests(path: "/api/recordings/rules", method: "POST").first)
        XCTAssertEqual((try JSONSerialization.jsonObject(with: sent.body) as? [String: Any])?["stableId"] as? String, "a")
    }

    // MARK: After the provider reordered its list

    func testTheGuideFindsAChannelWhereItIsNow() throws {
        let (_, browse, server) = try signedIn([row(0, "b"), row(1, "a"), row(2, nil)])
        defer { server.http.stop() }
        XCTAssertEqual(browse.guideRow(id: "1:pos_0", identityKey: channel(0, "a").identityKey)?.stableId, "a")
        XCTAssertEqual(browse.programmes(for: channel(0, "a")).map(\.title), ["On a"])
        XCTAssertNil(browse.guideRow(id: "1:pos_0", identityKey: channel(0, "gone").identityKey), "not the channel that took its place")
        XCTAssertEqual(browse.guideRow(id: "1:pos_0", identityKey: "1:pos_0")?.stableId, "b", "without an identity: by position")
        XCTAssertEqual(browse.guideRow(id: "1:pos_2", identityKey: channel(2, "a2").identityKey)?.rawID, "pos_2", "a row without one, too")
    }

    func testATopShelfCardPlaysItsOwnChannel() throws {
        let (app, browse, server) = try signedIn([row(0, "b"), row(1, "a")])
        defer { server.http.stop() }
        let link = PigTVLink.playURL(sourceId: 1, id: "pos_0", name: "Channel a", number: 5, stableId: "a")
        let found = app.channel(for: try XCTUnwrap(PigTVLink.parse(link)))
        XCTAssertEqual(found.stableId, "a")
        XCTAssertEqual(found.rawID, "pos_1")
        // The guide has not loaded: the link's own words, with the identity for the server to go by.
        browse.guide = []
        let built = app.channel(for: try XCTUnwrap(PigTVLink.parse(link)))
        XCTAssertEqual(built.stableId, "a")
        XCTAssertEqual(built.name, "Channel a")
        // A favourite that moved.
        browse.favourites = [channel(0, "b"), channel(7, "a")]
        XCTAssertEqual(app.channel(for: try XCTUnwrap(PigTVLink.parse(link))).rawID, "pos_7")
        // A link from an older card: by position.
        browse.guide = [row(0, "b"), row(1, "a")]
        XCTAssertEqual(app.channel(for: try XCTUnwrap(PigTVLink.parse(PigTVLink.playURL(sourceId: 1, id: "pos_0")))).stableId, "b")
    }

    func testTheTopShelfWritesTheIdentity() throws {
        let (_, browse, server) = try signedIn([row(0, "a+b&c"), row(1, nil)])
        defer { server.http.stop() }
        let snapshot = try XCTUnwrap(browse.topShelfSnapshot(now: Date()))
        XCTAssertEqual(snapshot.channels.map(\.stableId), ["a+b&c", nil])
        XCTAssertEqual(PigTVLink.parse(snapshot.channels[0].playURL)?.stableId, "a+b&c")
        XCTAssertNil(PigTVLink.parse(snapshot.channels[1].playURL)?.stableId)
        XCTAssertFalse(snapshot.channels[1].playURL.absoluteString.contains("stableId"))
        let read = try JSONDecoder().decode(TopShelfSnapshot.Entry.self,
                                            from: Data(#"{"id":"pos_0","sourceId":1,"name":"Old","programmes":[]}"#.utf8))
        XCTAssertNil(read.stableId, "a snapshot written by an older app still reads")
        // A favourite takes the now and next of its own row, not of the one at its old position.
        browse.guide = [row(0, "b"), row(1, "a")]
        browse.favourites = [channel(0, "a")]
        XCTAssertEqual(browse.topShelfSnapshot(now: Date())?.channels.first?.programmes.first?.title, "On a")
    }

    func testChannelUpGoesOnFromWhereTheChannelIsNow() {
        let list = [channel(0, "c"), channel(1, "b"), channel(2, "a"), channel(3, "d")]
        XCTAssertEqual(PlayerChannels.index(of: channel(0, "a"), in: list), 2)
        XCTAssertNil(PlayerChannels.index(of: channel(0, "gone"), in: list))
        XCTAssertEqual(ChannelWarmer.likelyNext(current: channel(0, "a"), previous: nil, justSwitched: false, list: list)?.stableId, "d")
        // A channel listed twice: its own listing, so channel up never sticks between the two.
        let twice = [channel(0, "a"), channel(1, "b"), channel(2, "a"), channel(3, "d")]
        XCTAssertEqual(PlayerChannels.index(of: channel(2, "a"), in: twice), 2)
    }

    // MARK: What a page shows

    /// Review of #646 (high). Before: a search's answer, newer than the loaded guide, was swapped for the channel the guide has
    /// at its position, so its Watch and Record were for that one, now with that one's identity.
    func testASearchAnswerIsNeverSwappedForTheChannelAtItsPosition() throws {
        let (app, browse, server) = try signedIn([row(0, "b"), row(1, "a")])
        defer { server.http.stop() }
        XCTAssertTrue(app.browse === browse)
        #if os(iOS)
        let search = SearchTouchModel(app: app, browse: browse)
        func hit(_ position: Int, _ stable: String) -> SearchTabItem {
            let channel = row(position, stable)
            return .programme(GuideSearchHit(channel: channel, programme: channel.programmes[0]))
        }
        func current(_ item: SearchTabItem) -> GuideSearchHit? {
            if case .programme(let hit) = search.current(item) { hit } else { nil }
        }
        XCTAssertEqual(current(hit(0, "a"))?.channel.stableId, "a")
        XCTAssertEqual(current(hit(0, "a"))?.channel.rawID, "pos_1", "where the loaded guide has it")
        XCTAssertEqual(current(hit(0, "new"))?.channel.stableId, "new", "one the guide does not have stays itself")
        XCTAssertNil(search.moved(hit(0, "new")))
        #endif
        XCTAssertEqual(browse.programmes(of: row(0, "a")).map(\.title), ["On a"], "what is on, on every page")
        XCTAssertEqual(browse.programmes(of: row(0, "new")).map(\.title), ["On new"])
    }

    /// Review of #646. Before: the channel that took a favourite's position had the heart too.
    func testAFavouriteIsNotTheChannelThatTookItsPosition() throws {
        let (_, browse, server) = try signedIn([row(0, "b"), row(1, "a")])
        defer { server.http.stop() }
        browse.favourites = [channel(0, "a")]
        XCTAssertFalse(browse.isFavourite(browse.guide[0]))
        XCTAssertTrue(browse.isFavourite(browse.guide[1]))
        XCTAssertFalse(browse.isFavourite(channel(0, "b")))
        XCTAssertTrue(browse.isFavourite(channel(5, "a")))
        XCTAssertTrue(browse.isFavourite(channel(0, nil)), "without an identity: by position")
    }

    /// Review of #646. Before: a channel whose old position a section heading has taken could not be played.
    func testAChannelWhosePositionAHeadingTookStillPlays() async throws {
        let now = Date().timeIntervalSince1970 * 1000
        let heading = GuideChannel(rawID: "pos_0", sourceId: 1, name: "### SPORTS ###", logo: nil, category: nil,
                                   programmes: [GuideProgramme(title: "⬇️⬇️⬇️", description: nil, startTime: now - 60_000, endTime: now + 60_000)],
                                   stableId: "h")
        let (app, browse, server) = try signedIn([heading, row(1, "a"), row(2, "b")])
        defer { server.http.stop() }
        XCTAssertTrue(browse.isGuideHeading(id: "1:pos_0"))
        XCTAssertTrue(browse.guideHeadings.contains(channel(9, "h")), "the heading, wherever it was listed")
        browse.favourites = [channel(0, "a")]
        XCTAssertEqual(browse.topShelfSnapshot(now: Date())?.channels.map(\.stableId), ["a"])
        app.zapList = [channel(0, "a"), channel(9, "h"), channel(2, "b")]
        XCTAssertEqual(app.playerZapList.map(\.stableId), ["a", "b"])
        app.beginPlayback(channel(0, "h"))
        XCTAssertNil(app.playback)
        app.beginPlayback(channel(0, "a"))
        let playback = try XCTUnwrap(app.playback)
        await app.endPlayback(playback)
    }

    /// Review of #646. Before: the player's list marked the channel at the old position, or none.
    func testThePlayersListMarksTheOneChannelPlaying() {
        func marked(_ playing: Channel, _ list: [Channel]) -> [Int] {
            list.indices.filter { PlayerChannels.isPlaying($0, in: list, playing: playing) }
        }
        XCTAssertEqual(marked(channel(0, "a"), [channel(0, "c"), channel(1, "b"), channel(2, "a")]), [2])
        XCTAssertEqual(marked(channel(0, "gone"), [channel(0, "c"), channel(1, "b")]), [])
        XCTAssertEqual(marked(channel(2, "a"), [channel(0, "a"), channel(1, "b"), channel(2, "a")]), [2], "listed twice: its own")
        XCTAssertEqual(marked(channel(9, "a"), [channel(0, "a"), channel(1, "b"), channel(2, "a")]), [0], "one row, never both")
        XCTAssertFalse(PlayerChannels.isPlaying(4, in: [], playing: channel(0, "a")))
    }

    /// Second review of #646 (high). Before: a day added to the loaded guide after the list was put in another order gave each
    /// row the programmes of the channel at its position, and Record on one booked the row's channel at that one's times.
    func testTheNextDaysProgrammesGoToTheirOwnChannel() async throws {
        let loaded = [row(0, "a"), row(1, "b"), row(2, nil)]
        let start = ((Date().timeIntervalSince1970 + 86_400) * 1000).rounded()
        func next(_ position: Int, _ stable: String?) -> GuideChannel {
            GuideChannel(rawID: "pos_\(position)", sourceId: 1, name: "Channel", logo: nil, category: nil,
                         programmes: [GuideProgramme(title: "Next \(stable ?? "p\(position)")", description: nil,
                                                     startTime: start, endTime: start + 3_600_000)], stableId: stable)
        }
        // A new channel at the top; the third row, from before identities, goes by its position.
        let rows = [next(0, "new"), next(1, "a"), next(3, "b"), next(2, "c")]
        let page = #"{"total":4,"channels":"# + String(decoding: try JSONEncoder().encode(rows), as: UTF8.self) + "}"
        let (_, browse, server) = try signedIn(loaded) { $0.path == "/api/library/guide" ? .json(page) : nil }
        defer { server.http.stop() }
        await browse.extendGuideForward()
        XCTAssertEqual(browse.guide.map { $0.programmes.last?.title }, ["Next a", "Next b", "Next c"])
        XCTAssertEqual(browse.guide.map(\.programmes.count), [2, 2, 2])
    }
}
