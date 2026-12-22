import XCTest
@testable import BiliKit

final class LiveTests: XCTestCase {
    func testRecommendationPagesDoNotUseFollowedRooms() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LivePageStub.self]
        let client = BiliClient(persistent: false, configuration: configuration)
        client.setCurrentUser(BiliUser(id: 123, name: "账号", avatarURL: nil, level: 1, vipStatus: false))
        let first = try await client.liveRooms(.recommended, page: 1)
        let second = try await client.liveRooms(.recommended, page: 2)
        let follows = try await client.liveRooms(.following, page: 1)
        let end = try await client.liveRooms(.recommended, page: 3)
        XCTAssertEqual(first.rooms.map(\.id), [101])
        XCTAssertEqual(second.rooms.map(\.id), [102])
        XCTAssertTrue(first.more && second.more)
        XCTAssertEqual(follows.rooms.map(\.id), [900])
        XCTAssertFalse(follows.more)
        XCTAssertTrue(end.rooms.isEmpty)
        XCTAssertFalse(end.more)
        let onlyFollowed = try await client.liveRooms(.recommended, page: 5)
        XCTAssertTrue(onlyFollowed.rooms.isEmpty)
        XCTAssertTrue(onlyFollowed.more)
        do {
            _ = try await client.liveRooms(.recommended, page: 4)
            XCTFail("缺少推荐字段时不应拿关注列表填充")
        } catch BiliError.decode { }
    }

    func testRoomLinksAreDistinctFromVideoIDsAndSearchTerms() {
        XCTAssertEqual(LiveLink.roomID("https://live.bilibili.com/123?from=search#top"), 123)
        XCTAssertEqual(LiveLink.roomID(" live.bilibili.com/blanc/456/ "), 456)
        for text in ["123", "https://www.bilibili.com/video/BV1xx411c7mD",
                     "https://live.bilibili.com.evil.invalid/123", "https://live.bilibili.com/0",
                     "https://live.bilibili.com/1/more", "file://live.bilibili.com/3"] {
            XCTAssertNil(LiveLink.roomID(text))
        }
    }

    func testAreasAndRecommendationCards() throws {
        let area = try decode(LiveArea.self, #"{"id":2,"name":"网游","list":[{"id":"86","name":"游戏"},{}]}"#)
        XCTAssertEqual(area.children.map(\.id), [86])
        let result = try decode(LiveList.self, """
        {"recommend_room_list":[{"roomid":"10001","uid":51,"title":"直播","uname":"主播",
        "cover":"//i0.hdslb.com/a.jpg","area_v2_name":"游戏","online":"12345"}]}
        """)
        let room = try XCTUnwrap(result.rooms.first)
        XCTAssertEqual(room.id, 10001)
        XCTAssertEqual(room.popularity, 12345)
        XCTAssertEqual(room.cover?.scheme, "https")
        XCTAssertEqual(room.area, "游戏")
    }

    func testFollowingOnlyShowsUniqueOnlineRooms() throws {
        let list = try decode(LiveList.self, """
        {"count":4,"rooms":[{"room_id":"12","live_status":"1","nickname":"UP","cover_from_user":"//i0.hdslb.com/c.jpg"},
        {"roomid":12},{"roomid":13,"live_status":0},{"roomid":14,"live_status":2},{}]}
        """)
        XCTAssertEqual(list.rooms.map(\.id), [12])
        XCTAssertEqual(list.rooms.first?.name, "UP")
        XCTAssertTrue(try decode(LiveList.self, #"{"count":0,"list":null}"#).rooms.isEmpty)
        XCTAssertThrowsError(try decode(LiveList.self, "{}"))
    }

    func testGuestDoesNotRequestFollowing() async {
        do {
            _ = try await BiliClient(persistent: false).liveRooms(.following, page: 1)
            XCTFail("访客应提示登录")
        } catch BiliError.notLoggedIn {} catch { XCTFail(error.localizedDescription) }
    }

    func testRoomPreviewUnderstandsStringRoomNumbers() throws {
        let data = #"{"modules":{"module_dynamic":{"major":{"live_rcmd":{"content":"{\"live_play_info\":{\"room_id\":\"1234\",\"title\":\"直播\"}}"}}}}}"#
        let post = try decode(MomentBody.self, data)
        guard case .preview(_, _, _, let url) = post.media else { return XCTFail("直播卡片缺失") }
        XCTAssertEqual(url, LiveLink.url(1234))
    }

    func testRealQualityAndSystemHLSSelection() throws {
        let data = """
        {"room_id":"456","uid":789,"live_status":1,"playurl_info":{"playurl":{
         "g_qn_desc":[{"qn":250,"desc":"超清"},{"qn":10000,"desc":"原画"}],
         "stream":[{"protocol_name":"http_hls","format":[{"codec":[
           {"codec_name":"avc","current_qn":250,"accept_qn":[10000,250],"base_url":"/a.m3u8?",
            "url_info":[{"host":"https://x.bilivideo.com","extra":"sig=a%2Bb"},{"host":"https://invalid.test"}]}]}]},
         {"protocol_name":"http_stream","format":[{"codec":[
           {"codec_name":"avc","current_qn":250,"base_url":"/a.flv","url_info":[{"host":"https://x.bilivideo.com"},
           {"host":"https://x.bilivideo.com"},{"host":"file://local"},{"host":"https://b.bilivideo.com"}]}]}]}]}}}
        """
        let info = try decode(LiveStream.self, data)
        XCTAssertEqual(info.qualities, [10000,250])
        let mpv = info.candidates(system: false, requested: 10000)
        XCTAssertEqual(mpv.map(\.quality), [250,250,250])
        XCTAssertEqual(mpv.map(\.isHLS), [false,true,false])
        XCTAssertEqual(info.label(250), "超清")
        let system = info.candidates(system: true, requested: 10000)
        XCTAssertEqual(system.map(\.url.absoluteString), ["https://x.bilivideo.com/a.m3u8?sig=a%2Bb"])
    }

    func testRestrictedAndOfflineRoomsDoNotExposeStreams() throws {
        for flags in [#""live_status":0"#, #""live_status":2"#, #""live_status":1,"is_hidden":true"#,
                      #""live_status":1,"encrypted":true,"pwd_verified":false"#, #""live_status":1,"is_locked":1"#] {
            let value = try decode(LiveStream.self, "{\"room_id\":12,\(flags),\"playurl_info\":null}")
            XCTAssertNotNil(value.restriction)
            XCTAssertTrue(value.candidates(system: false, requested: 10000).isEmpty)
        }
        XCTAssertThrowsError(try decode(LiveStream.self, "{}"))
    }

    func testChatAuthenticationAndMalformedFrames() throws {
        let ok = LivePacket.make(operation: 8, body: Data(#"{"code":0}"#.utf8))
        XCTAssertEqual(try LivePacket.events(ok), [.connected])
        let refused = LivePacket.make(operation: 8, body: Data(#"{"code":-101}"#.utf8))
        XCTAssertThrowsError(try LivePacket.events(refused))
        XCTAssertEqual(try LivePacket.events(Data(repeating: 0, count: 16)), [])
        XCTAssertEqual(try LivePacket.events(ok.dropLast()), [])
        XCTAssertEqual(try LivePacket.events(LivePacket.make(operation: 3)), [])
    }

    func testCompressedChatBatchAndNonChatEvents() throws {
        // zlib-compressed pair of synthetic DANMU_MSG frames (protocol version 2).
        let data = try XCTUnwrap(Data(base64Encoded: "AAAAawAQAAIAAAAFAAAAAXicY2BgCGEQYAABViBmrFZKzk1RslJycfTzDY33DXZX0lHKzEvLV7KKjjbQMdQxMtUxNDM3NzcyNI3VUSouKUpNzFXSiTbUUSrLTC1PLVKKja1loIGZANexJ7k="))
        let gift = LivePacket.make(operation: 5, body: Data(#"{"cmd":"SEND_GIFT"}"#.utf8))
        let line = LivePacket.Event.message(LiveChatMessage(author: "viewer", text: "stream", color: 0xffffff))
        XCTAssertEqual(try LivePacket.events(gift + data), [line, line])
    }

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(text.utf8))
    }
}

private final class LivePageStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        let page = query?.first { $0.name == "page" }?.value.flatMap(Int.init) ?? 0
        XCTAssertGreaterThan(page, 0)
        XCTAssertEqual(url.host, "api.live.bilibili.com")
        let data: String
        if url.path == "/xlive/web-ucenter/v1/xfetter/GetWebList" || page == 4 {
            data = #"{"rooms":[{"roomid":900}],"count":1}"#
        } else if page == 5 {
            data = #"{"recommend_room_list":[{"roomid":900,"follow_status":1}]}"#
        } else {
            XCTAssertEqual(url.path, "/xlive/web-interface/v1/webMain/getList")
            let row = page == 3 ? "" : #"{"roomid":\#(100 + page)}"#
            data = #"{"recommend_room_list":[\#(row)],"rooms":[{"roomid":900}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"code":0,"data":\#(data)}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
