import Foundation
import XCTest
@testable import BiliKit

final class MomentTests: XCTestCase {
    func testOpusTextPhotosAndForwardedRichText() throws {
        let payload = #"""
        {"items":[
          {"id_str":"1","type":"DYNAMIC_TYPE_DRAW","modules":{"module_dynamic":{"desc":null,"major":{
            "draw":null,"opus":{"title":"","pics":[],"summary":{"text":"第一行\n第二行","rich_text_nodes":[{"text":"第一行"}]}}}}}},
          {"id_str":"2","type":"DYNAMIC_TYPE_DRAW","modules":{"module_dynamic":{"desc":{"text":"旧摘要"},"major":{
            "opus":{"title":"标题","pics":[{"url":"//example.com/a"},null,{"src":"http://example.com/b"}],
                    "summary":{"text":"正文"}}}}}},
          {"id_str":"3","type":"DYNAMIC_TYPE_FORWARD","modules":{"module_dynamic":{"desc":{"text":"转发"}}},
            "orig":{"type":"DYNAMIC_TYPE_WORD","modules":{"module_dynamic":{"major":{"opus":{
              "summary":{"text":"  ","rich_text_nodes":[{"text":"你好 "},null,{"orig_text":"@朋友"},{"emoji":{"text":"[笑]"}}]}}}}}}},
          {"id_str":"4","modules":{"module_dynamic":{"desc":{"text":"保留旧正文"},"major":{"draw":{"items":[]}}}}},
          {"id_str":"5","type":"DYNAMIC_TYPE_ARTICLE","modules":{"module_dynamic":{"major":{"opus":{
             "title":"文章","summary":{"text":"摘要"},"jump_url":"//www.bilibili.com/opus/5"}}}}}
        ]}
        """#
        let posts = try JSONDecoder().decode(FollowingDTO.self, from: Data(payload.utf8)).posts
        XCTAssertEqual(posts.count, 5)
        guard posts.count == 5 else { return }
        XCTAssertEqual(posts[0].body.text, "第一行\n第二行")
        XCTAssertEqual(posts[0].body.kind, "文字")
        XCTAssertNil(posts[0].body.media)
        XCTAssertEqual(posts[1].body.text, "标题\n正文")
        guard case .photos(let photos) = posts[1].body.media else { return XCTFail("图片丢失") }
        XCTAssertEqual(photos.map(\.absoluteString), ["https://example.com/a","https://example.com/b"])
        XCTAssertEqual(posts[2].body.text, "转发")
        XCTAssertEqual(posts[2].original?.text, "你好 @朋友[笑]")
        XCTAssertEqual(posts[3].body.text, "保留旧正文")
        guard case .preview(let title, _, _, let url) = posts[4].body.media else { return XCTFail("专栏丢失") }
        XCTAssertEqual(title, "文章")
        XCTAssertEqual(url?.absoluteString, "https://www.bilibili.com/opus/5")
    }

    func testMixedPostsKeepTextPhotosSharesAndMedia() throws {
        let payload = #"""
        {"has_more":true,"offset":"cursor","items":[
        {"id_str":"900000000000000123","type":"DYNAMIC_TYPE_WORD","modules":{
          "module_author":{"name":"甲","mid":"42"},"module_dynamic":{"desc":{"text":"纯文字"}},
          "module_stat":{"like":{"count":8},"forward":{"count":"2"},"comment":{"count":56}}}},
        null,{"id_str":"2","modules":{"module_dynamic":{"major":{"draw":{"items":[
          {"src":"//example.com/photo.jpg"},null,{"src":"https://example.com/next.jpg"}]}}}}},
        {"id_str":"3","type":"DYNAMIC_TYPE_FORWARD","modules":{"module_dynamic":{"desc":{"text":"转发文案"}}},
          "orig":{"modules":{"module_author":{"name":"原作者"},"module_dynamic":{"major":{"archive":{
          "bvid":"BV1xx411c7mD","aid":7,"title":"原视频"}}}}}},
        {"id_str":"4","modules":{"module_dynamic":{"major":{"article":{"title":"文章","covers":["//example.com/a"],
          "jump_url":"//www.bilibili.com/read/cv1"}}}}},
        {"id_str":"5","modules":{"module_dynamic":{"major":{"live_rcmd":{
          "content":"{\"live_play_info\":{\"title\":\"测试直播\",\"room_id\":88}}"}}}}},
        {"id_str":"6","modules":{"module_dynamic":{"major":{"pgc":{"epid":"123","title":"第 1 集"}}}}},
        {"id_str":"7","modules":{"module_dynamic":{"major":{"ugc_season":{"bvid":"BV1BAUYzFE5e"}}}}},
        {"id_str":"8","modules":{"module_dynamic":{"major":{"common":{"jump_url":"https://bilibili.com.invalid/"}}}}},
        {"id_str":"9","type":"DYNAMIC_TYPE_FORWARD","modules":{"module_dynamic":{}},"orig":null}
        ]}
        """#
        let page = try JSONDecoder().decode(FollowingDTO.self, from: Data(payload.utf8))
        let posts = page.posts
        XCTAssertEqual(posts.count, 9)
        guard posts.count == 9 else { return }
        XCTAssertEqual(posts.first?.url.absoluteString, "https://t.bilibili.com/900000000000000123")
        XCTAssertEqual(posts[0].body.text, "纯文字")
        XCTAssertEqual(posts[0].body.author?.id, 42)
        XCTAssertEqual([posts[0].likes, posts[0].forwards, posts[0].replies], ["8","2","56"])
        guard case .photos(let photos) = posts[1].body.media,
              case .video(let shared) = posts[2].original?.media,
              case .preview(let article, _, _, let link) = posts[3].body.media,
              case .preview(_, _, _, let room) = posts[4].body.media,
              case .preview(_, _, _, let unknown) = posts[7].body.media else { return XCTFail("动态类型不匹配") }
        XCTAssertEqual(photos.map(\.scheme), ["https", "https"])
        XCTAssertEqual(posts[2].body.text, "转发文案")
        XCTAssertEqual(shared.authorName, "原作者")
        XCTAssertEqual(shared.aid, 7)
        XCTAssertEqual(article, "文章")
        XCTAssertEqual(link?.absoluteString, "https://www.bilibili.com/read/cv1")
        XCTAssertEqual(room?.absoluteString, "https://live.bilibili.com/88")
        XCTAssertNil(unknown)
        XCTAssertNil(posts[8].original)
        XCTAssertEqual(page.cards.map(\.id), ["ep123","BV1BAUYzFE5e"])
    }

    @MainActor func testReadIndicatorsSurviveRefreshButNotNewPostsOrAccountChanges() async throws {
        let suite = "MomentTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        func timeline(_ account: Int64, fixture: String = "normal") -> MomentTimeline {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [MomentStub.self]
            config.httpAdditionalHeaders = ["X-Fixture": fixture]
            let client = BiliClient(persistent: false, configuration: config)
            client.api.cookies.merge(["buvid3": "stub"])
            client.setCurrentUser(BiliUser(id: account, name: "fixture", avatarURL: nil, level: 0, vipStatus: false))
            return MomentTimeline(client: client, defaults: defaults)
        }

        let failed = timeline(77, fixture: "fail")
        await failed.loadAuthors()
        await failed.select(failed.authors.first)
        XCTAssertNotNil(failed.error)
        XCTAssertEqual(failed.authors.first?.hasUpdate, true)

        let first = timeline(77)
        await first.loadAuthors()
        XCTAssertEqual(first.authors.first?.hasUpdate, true)
        await first.select(first.authors.first)
        XCTAssertEqual(first.authors.first?.hasUpdate, false)
        await first.select(nil)
        await first.loadAuthors()
        XCTAssertEqual(first.authors.first?.hasUpdate, false)

        let other = timeline(78)
        await other.loadAuthors()
        XCTAssertEqual(other.authors.first?.hasUpdate, true)
        let reopened = timeline(77, fixture: "new")
        await reopened.loadAuthors()
        XCTAssertEqual(reopened.authors.first?.hasUpdate, false)
        await reopened.load()
        XCTAssertEqual(reopened.authors.first?.hasUpdate, true)

        await first.select(first.authors.first)
        let acknowledged = timeline(77, fixture: "ack")
        await acknowledged.loadAuthors()
        XCTAssertEqual(acknowledged.authors.first?.hasUpdate, false)
        await acknowledged.select(acknowledged.authors.first)
        let updated = timeline(77)
        await updated.loadAuthors()
        XCTAssertEqual(updated.authors.first?.hasUpdate, true)
    }

    @MainActor func testSeparateFiltersCursorsRefreshAndAccountBoundary() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MomentStub.self]
        let client = BiliClient(persistent: false, configuration: config)
        client.api.cookies.merge(["buvid3":"stub"])
        let timeline = MomentTimeline(client: client)
        await timeline.load()
        XCTAssertNotNil(timeline.error)
        client.setCurrentUser(BiliUser(id: 77, name: "fixture", avatarURL: nil, level: 0, vipStatus: false))
        await timeline.loadAuthors()
        let author = try XCTUnwrap(timeline.authors.first)
        XCTAssertEqual(author.name, "已关注")
        XCTAssertTrue(author.hasUpdate)
        XCTAssertEqual(timeline.authors.count, 1)
        await timeline.load()
        XCTAssertNil(timeline.error)
        XCTAssertTrue(timeline.hasMore)
        XCTAssertEqual(timeline.posts.map(\.id), ["10","11"])
        let clips = try await client.videos(in: .following)
        XCTAssertEqual(clips.cards.map(\.id), ["BV1xx411c7mD"])
        XCTAssertEqual(clips.offset, "videos")
        await timeline.load(refresh: false)
        XCTAssertEqual(timeline.posts.map(\.id), ["10","11","12"])
        XCTAssertFalse(timeline.hasMore)
        await timeline.select(author)
        XCTAssertEqual(timeline.posts.map(\.id), ["13"])
        XCTAssertFalse(timeline.hasMore)
        await timeline.select(nil)
        XCTAssertEqual(timeline.posts.map(\.id), ["10","11"])
        XCTAssertTrue(timeline.hasMore)

        // A failed refresh with cached results must retry page one, not advance the cursor.
        client.setCurrentUser(nil)
        await timeline.load()
        XCTAssertNotNil(timeline.error)
        client.setCurrentUser(BiliUser(id: 77, name: "fixture", avatarURL: nil, level: 0, vipStatus: false))
        await timeline.retry()
        XCTAssertNil(timeline.error)
        XCTAssertEqual(timeline.posts.map(\.id), ["10","11"])
    }
}

private final class MomentStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://t.bilibili.com/")
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let q = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value ?? "") })
        let data: String
        let fixture = request.value(forHTTPHeaderField: "X-Fixture")
        if fixture == "fail", q["host_mid"] != nil {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotLoadFromNetwork))
            return
        }
        if fixture == "ack", url.path.hasSuffix("/portal") {
            data = #"{"up_list":[{"mid":12,"uname":"已关注","has_update":false}]}"#
        } else if fixture == "new", url.path.hasSuffix("/feed/all") {
            data = #"{"items":[{"id_str":"14","modules":{"module_author":{"mid":12}}}]}"#
        } else if url.path == "/x/polymer/web-dynamic/v1/portal" {
            data = #"{"up_list":[{"mid":12,"uname":"已关注","has_update":1},{"mid":"12","uname":"重复"}]}"#
        } else {
            XCTAssertEqual(url.path, "/x/polymer/web-dynamic/v1/feed/all")
            if q["type"] == "video" {
                XCTAssertNil(q["features"])
                XCTAssertNil(q["offset"])
                XCTAssertNil(q["host_mid"])
                data = #"{"offset":"videos","has_more":true,"items":[{"id_str":"1","modules":{"module_dynamic":{"major":{"archive":{"bvid":"BV1xx411c7mD"}}}}}]}"#
            } else {
                XCTAssertEqual(q["type"], "all")
                XCTAssertEqual(q["features"], "itemOpusStyle")
                if q["host_mid"] != nil {
                    XCTAssertEqual(q["host_mid"], "12")
                    XCTAssertNil(q["offset"])
                    XCTAssertEqual(q["page"], "1")
                    data = #"{"has_more":false,"items":[{"id_str":"13","modules":{}}]}"#
                } else if q["page"] == "2" {
                    XCTAssertEqual(q["offset"], "mixed")
                    data = #"{"offset":"mixed","has_more":true,"items":[{"id_str":"11","modules":{}},{"id_str":"12","modules":{}}]}"#
                } else {
                    XCTAssertNil(q["offset"])
                    data = #"{"offset":"mixed","has_more":true,"items":[{"id_str":"10","modules":{}},{"id_str":"11","modules":{}}]}"#
                }
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{\"code\":0,\"data\":\(data)}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
