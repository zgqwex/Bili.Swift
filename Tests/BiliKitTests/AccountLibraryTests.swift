import Foundation
import XCTest
@testable import BiliKit

/// Only in-memory sessions with synthetic cookies use this protocol. Never post to a real account.
private final class LibraryStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let data = reply(url)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(data.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func reply(_ url: URL) -> String {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let params = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        if request.httpMethod == "POST" {
            var data = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 1024)
                while true {
                    let read = stream.read(&bytes, maxLength: bytes.count)
                    guard read > 0 else { break }
                    data.append(contentsOf: bytes.prefix(read))
                }
            }
            let form = URLComponents(string: "https://stub.invalid/?" + String(decoding: data, as: UTF8.self))?.queryItems ?? []
            let fields = Dictionary(uniqueKeysWithValues: form.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(fields["csrf"], "test-token")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Cookie")?.contains("SESSDATA=stub") == true)
            switch url.path {
            case "/x/web-interface/archive/like":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://www.bilibili.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://www.bilibili.com/video/BVfixture")
                XCTAssertEqual(fields["like"], fields["aid"] == "102" ? "2" : "1")
            case "/x/web-interface/coin/add":
                XCTAssertEqual(fields["select_like"], "0")
                XCTAssertEqual(fields["multiply"], fields["aid"] == "100" ? "2" : "1")
                if fields["aid"] == "103" { return #"{"code":34003,"message":"硬币不足"}"# }
            case "/x/v3/fav/resource/deal":
                XCTAssertEqual(fields["type"], "2")
                XCTAssertEqual(fields["rid"], "100")
                XCTAssertEqual(fields["add_media_ids"], "22")
                XCTAssertEqual(fields["del_media_ids"], "11")
            case "/x/v2/history/toview/del", "/x/v2/history/toview/add":
                if fields["aid"] == "101" { return #"{"code":-400,"message":"test failure"}"# }
                XCTAssertEqual(fields["aid"], "100")
            case "/x/v2/history/delete":
                XCTAssertEqual(fields["kid"], "archive_100")
            default: XCTFail("Unexpected POST \(url.path)")
            }
            return #"{"code":0}"#
        }
        switch url.path {
        case "/x/web-interface/archive/relation":
            switch params["aid"] {
            case "102": return #"{"code":0,"data":{"like":true,"coin":1}}"#
            case "104": return #"{"code":0,"data":{"like":true}}"#
            default: return #"{"code":0,"data":{"like":false,"coin":0}}"#
            }
        case "/x/v3/fav/folder/created/list-all":
            XCTAssertEqual(params["up_mid"], "42")
            let state = params["rid"] == "100" ? 1 : 0
            return """
            {"code":0,"data":{"list":[{"id":"11","title":"A","media_count":2,"fav_state":\(state)},
                {"id":22,"title":"B","media_count":"0","fav_state":0}]}}
            """
        case "/x/v3/fav/folder/collected/list":
            return #"{"code":0,"data":{"list":[{"type":21,"id":"11","title":"S","media_count":1}]}}"#
        case "/x/v3/fav/resource/list":
            if params["media_id"] == "22" { return #"{"code":0,"data":{"medias":null}}"# }
            return """
            {"code":0,"data":{"medias":[null,{"type":2,"attr":9,"bvid":"BVdisabled"},
                {"id":100,"type":"2","bv_id":"BVfirst","title":"A","upper":{"name":"UP"},"cnt_info":{"play":"102"}},
                {"id":100,"bvid":"BVfirst"}],"has_more":false}}
            """
        case "/x/space/fav/season/list":
            XCTAssertEqual(params["season_id"], "11")
            return #"{"code":0,"data":{"medias":[{"id":101,"bvid":"BVsecond"}]}}"#
        case "/x/v2/history/toview":
            return #"{"code":0,"data":{"list":[{"aid":"100","bvid":"BVfirst","owner":{"name":"UP"}},null]}}"#
        case "/x/web-interface/history/cursor":
            XCTAssertEqual(params["type"], "archive")
            if params["max"] != nil {
                XCTAssertEqual(params["max"], "12")
                XCTAssertEqual(params["view_at"], "123")
                XCTAssertEqual(params["business"], "archive")
                return """
                {"code":0,"data":{"list":[{"history":{"business":"archive","bvid":"BVfirst"},"progress":1},
                    {"history":{"business":"archive","bvid":"BVsecond"},"progress":-1,"duration":30}]}}
                """
            }
            return """
            {"code":0,"data":{"cursor":{"max":12,"view_at":"123","business":"archive"},"list":[
                {"history":{"business":"live"}},null,{"history":{"business":"archive","oid":"100",
                "cid":"8","bvid":"BVfirst","page":3},"view_at":"123","duration":90,"progress":"35"}]}}
            """
        case "/x/player/v2": return #"{"code":0,"data":{"last_play_cid":"8","last_play_time":35600}}"#
        default: XCTFail("Unexpected GET \(url.path)"); return #"{"code":-400}"#
        }
    }
}

final class AccountLibraryTests: XCTestCase {
    private func makeClient() -> BiliClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LibraryStub.self]
        let client = BiliClient(persistent: false, configuration: config)
        client.api.cookies.merge(["SESSDATA": "stub", "bili_jct": "test-token"])
        client.setCurrentUser(BiliUser(id: 42, name: "test", avatarURL: nil, level: 0, vipStatus: false))
        return client
    }

    private func video(_ aid: Int, copyright: Int = 1, author: Int = 77) throws -> VideoDetail {
        let json = """
        {"aid":\(aid),"bvid":"BVfixture","copyright":\(copyright),"owner":{"mid":\(author)},
         "stat":{"like":100,"coin":12}}
        """
        return try JSONDecoder().decode(ViewDTO.self, from: Data(json.utf8)).detail
    }

    @MainActor
    func testReactionsUseServerAndRespectCoinLimit() async throws {
        let reactions = VideoReactions(client: makeClient())
        await reactions.load(try video(100))
        XCTAssertTrue(reactions.ready)
        XCTAssertFalse(reactions.liked)
        XCTAssertEqual(reactions.remaining, 2)
        await reactions.setLiked(true)
        XCTAssertTrue(reactions.liked)
        XCTAssertEqual(reactions.likeCount, "101")
        await reactions.sendCoins(0)
        await reactions.sendCoins(3)
        XCTAssertEqual(reactions.coins, 0)
        await reactions.sendCoins(2)
        await reactions.sendCoins(1)
        XCTAssertEqual(reactions.coins, 2)
        XCTAssertEqual(reactions.remaining, 0)
        XCTAssertEqual(reactions.coinCount, "14")

        await reactions.load(try video(102))
        XCTAssertTrue(reactions.liked)
        XCTAssertEqual(reactions.remaining, 1)
        await reactions.setLiked(false)
        XCTAssertFalse(reactions.liked)
        XCTAssertEqual(reactions.likeCount, "99")
        await reactions.sendCoins(1)
        XCTAssertEqual(reactions.coins, 2)
        XCTAssertEqual(reactions.coinCount, "13")
        XCTAssertFalse(reactions.liked)

        await reactions.load(try video(101, copyright: 2))
        XCTAssertEqual(reactions.remaining, 1)
        await reactions.sendCoins(2)
        XCTAssertEqual(reactions.coins, 0)
        await reactions.sendCoins(1)
        XCTAssertEqual(reactions.remaining, 0)
        await reactions.load(try video(101, author: 42))
        XCTAssertEqual(reactions.remaining, 0)
        await reactions.sendCoins(1)
        XCTAssertEqual(reactions.coins, 0)
    }

    @MainActor
    func testReactionsRejectMissingStatusAndChangedAccount() async throws {
        let client = makeClient()
        let reactions = VideoReactions(client: client)
        await reactions.load(try video(104))
        XCTAssertNotNil(reactions.readError)
        XCTAssertFalse(reactions.ready)
        await reactions.sendCoins(1)
        XCTAssertEqual(reactions.coins, 0)
        await reactions.load(try video(103))
        await reactions.sendCoins(1)
        XCTAssertTrue(reactions.actionError?.contains("硬币不足") == true)
        XCTAssertEqual(reactions.coins, 0)
        XCTAssertFalse(reactions.pending)
        reactions.dismissError()
        client.api.cookies.merge(["DedeUserID":"77"])
        await reactions.setLiked(true)
        XCTAssertNotNil(reactions.actionError)
        XCTAssertFalse(reactions.liked)
        client.setCurrentUser(nil)
        XCTAssertFalse(reactions.ready)
        XCTAssertEqual(reactions.remaining, 0)
        await reactions.setLiked(true)
        XCTAssertFalse(reactions.liked)
        let guest = VideoReactions(client: client)
        await guest.load(try video(100))
        XCTAssertFalse(guest.ready)
    }

    @MainActor
    func testFolderTypesMembershipAndDelta() async throws {
        let library = AccountLibrary(client: makeClient(), defaults: nil)
        await library.load(.favorites)
        XCTAssertEqual(library.folders.map(\.kind), [.created, .created, .season])
        XCTAssertEqual(Set(library.folders.map(\.id)).count, 3)
        XCTAssertEqual(library.cards(.favorites).map(\.id), ["BVfirst"])
        let card = try XCTUnwrap(library.cards(.favorites).first)
        XCTAssertEqual(card.playCountText, "102")
        let selection = try await library.selection(for: card)
        XCTAssertEqual(selection.original, [11])
        try await library.save(selection, in: [22])
        XCTAssertTrue(library.cards(.favorites).isEmpty)
        XCTAssertEqual(library.folders.map(\.count), [1, 1, 1])
        XCTAssertTrue(library.contains(card.id, in: .favorites))
        await library.load(.favorites, folder: library.folders.last)
        XCTAssertEqual(library.cards(.favorites).map(\.id), ["BVsecond"])
        await library.load(.favorites, folder: library.folders[1])
        XCTAssertTrue(library.cards(.favorites).isEmpty)
        XCTAssertNil(library.errorMessage)
    }

    @MainActor
    func testLaterUsesServerOnlyAndFailureKeepsState() async throws {
        let client = makeClient()
        let suite = "BiliSwift.Tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = LocalLibrary(userID: 42, defaults: defaults)
        let localOnly = VideoCard(id: "BVold", title: "old", coverURL: nil, authorName: "", authorAvatarURL: nil,
                                  durationText: "", playCountText: "", danmakuCountText: "", aid: 101)
        old.toggle(localOnly, in: .later)
        let library = AccountLibrary(client: client, defaults: defaults)
        await library.load(.later)
        XCTAssertEqual(library.cards(.later).map(\.id), ["BVfirst"])
        let card = try XCTUnwrap(library.cards(.later).first)
        try await library.setLater(card, add: false)
        XCTAssertFalse(library.contains(card.id, in: .later))
        try await library.setLater(card, add: true)
        XCTAssertTrue(library.contains(card.id, in: .later))
        do {
            try await library.setLater(localOnly, add: true)
            XCTFail("A rejected change must not appear successful")
        } catch BiliError.api(-400, _) {}
        XCTAssertTrue(library.pending.isEmpty)
        XCTAssertEqual(library.cards(.later), [card])
        XCTAssertEqual(LocalLibrary(userID: 42, defaults: defaults).cards(.later), [localOnly])
        await client.logout()
        do {
            try await library.setLater(card, add: false)
            XCTFail("Expired sessions must not write")
        } catch BiliError.notLoggedIn {}
        let guest = AccountLibrary(client: client, defaults: defaults)
        await guest.load(.later)
        XCTAssertTrue(guest.cards(.later).isEmpty)
    }

    @MainActor
    func testHistoryCursorDedupResumeAndDeletion() async throws {
        let library = AccountLibrary(client: makeClient(), defaults: nil)
        await library.load(.history)
        XCTAssertTrue(library.hasMore)
        await library.load(.history, refresh: false)
        XCTAssertFalse(library.hasMore)
        XCTAssertEqual(library.cards(.history).map(\.id), ["BVfirst", "BVsecond"])
        let record = try XCTUnwrap(library.record(for: "BVfirst"))
        XCTAssertEqual(record.resumeSeconds, 35)
        XCTAssertEqual(record.cid, 8)
        XCTAssertEqual(record.part, 3)
        XCTAssertTrue(library.record(for: "BVsecond")?.finished == true)
        try await library.removeHistory(record.card)
        XCTAssertNil(library.record(for: "BVfirst"))
        XCTAssertEqual(library.cards(.history).map(\.id), ["BVsecond"])
    }

    func testLastPlayIsMilliseconds() throws {
        let data = Data(#"{"last_play_cid":"8","last_play_time":35600}"#.utf8)
        let result = try JSONDecoder().decode(LastPlayDTO.self, from: data)
        XCTAssertEqual(result.cid, 8)
        XCTAssertEqual(result.seconds, 35)
    }

    func testEpisodeHistoryUsesWebLinkAndNoArchiveID() throws {
        let data = Data(#"{"list":[{"history":{"business":"pgc","oid":12,"epid":"123"},"show_title":"第一集"}]}"#.utf8)
        let episode = try XCTUnwrap(JSONDecoder().decode(HistoryDTO.self, from: data).records.first?.card)
        XCTAssertEqual(episode.episodeURL?.absoluteString, "https://www.bilibili.com/bangumi/play/ep123")
        XCTAssertEqual(episode.title, "第一集")
        XCTAssertNil(episode.aid)
    }
}
