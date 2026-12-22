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
            if url.path == "/x/dynamic/feed/dyn/thumb" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
                XCTAssertEqual(params["csrf"], "test-token")
                let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                XCTAssertEqual(object?["dyn_id_str"] as? String, "970000000000000000")
                XCTAssertEqual(object?["up"] as? Int, 2)
                return #"{"code":0}"#
            }
            let form = URLComponents(string: "https://stub.invalid/?" + String(decoding: data, as: UTF8.self))?.queryItems ?? []
            let fields = Dictionary(uniqueKeysWithValues: form.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(fields["csrf"], "test-token")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Cookie")?.contains("SESSDATA=stub") == true)
            switch url.path {
            case "/web_im/v1/web_im/send_msg":
                XCTAssertEqual(url.host, "api.vc.bilibili.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://message.bilibili.com")
                XCTAssertEqual(fields["csrf_token"], "test-token")
                XCTAssertEqual(fields["msg[sender_uid]"], "42")
                XCTAssertEqual(fields["msg[receiver_id]"], "21")
                XCTAssertEqual(fields["msg[receiver_type]"], "1")
                XCTAssertEqual(fields["msg[msg_type]"], "1")
                let data = Data((fields["msg[content]"] ?? "").utf8)
                let body = try? JSONDecoder().decode([String: String].self, from: data)
                XCTAssertEqual(body?["content"], "你好 & +\n\"测试\"")
                if request.value(forHTTPHeaderField: "Cookie")?.contains("blocked=1") == true {
                    return #"{"code":21026,"message":"对方拒收"}"#
                }
            case "/session_svr/v1/session_svr/update_ack":
                XCTAssertEqual(url.host, "api.vc.bilibili.com")
                XCTAssertEqual(fields["talker_id"], "21")
                XCTAssertEqual(fields["session_type"], "1")
                XCTAssertEqual(fields["ack_seqno"], "43")
            case "/x/web-interface/archive/like/triple":
                XCTAssertEqual(fields["aid"], "106")
                return #"{"code":34003,"message":"硬币不足"}"#
            case "/x/v2/reply/add":
                XCTAssertEqual(fields["type"], "17")
                XCTAssertEqual(fields["oid"], "200")
                XCTAssertEqual(fields["message"], "你好&+")
                XCTAssertEqual(fields["root"], "32")
                XCTAssertEqual(fields["parent"], "33")
            case "/x/v2/reply/action":
                XCTAssertEqual(fields["rpid"], "34")
                XCTAssertEqual(fields["action"], "1")
            case "/x/relation/modify":
                XCTAssertEqual(fields["fid"], "22")
                XCTAssertEqual(fields["act"], "2")
            case "/x/v2/dm/post":
                XCTAssertEqual(fields["msg"], "弹幕测试")
                XCTAssertEqual(fields["oid"], "19")
                XCTAssertEqual(fields["pid"], "18")
                XCTAssertEqual(fields["progress"], "1500")
                XCTAssertEqual(fields["color"], "16711680")
                XCTAssertEqual(fields["mode"], "5")
                XCTAssertEqual(fields["fontsize"], "18")
            case "/x/web-interface/archive/like":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), "https://www.bilibili.com")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://www.bilibili.com/video/BVfixture")
                XCTAssertEqual(fields["like"], fields["aid"] == "102" ? "2" : "1")
            case "/x/web-interface/coin/add":
                XCTAssertEqual(fields["select_like"], fields["aid"] == "105" ? "1" : "0")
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
        case "/x/web-interface/card":
            XCTAssertEqual(params["mid"], "42")
            return #"{"code":0,"data":{"card":{"sign":"  个人签名  "}}}"#
        case "/x/web-interface/nav/stat":
            if request.value(forHTTPHeaderField: "Cookie")?.contains("testOffline=1") == true {
                return #"{"code":0,"data":{"following":0}}"#
            }
            return #"{"code":0,"data":{"dynamic_count":"0","following":327,"follower":"10234"}}"#
        case "/x/sys-msg/query_user_notify":
            XCTAssertEqual(url.host, "message.bilibili.com")
            XCTAssertEqual(params["page_size"], "20")
            if let cursor = params["cursor"] {
                XCTAssertEqual(cursor, "12345678901234567890")
                return #"{"code":0,"data":{"system_notify_list":[]}}"#
            }
            let rows = (1...20).map { n in
                #"""
                {"id":"\#(n)","title":"通知","time_at":"2026-12-21 12:34:56","cursor_str":"12345678901234567890",
                 "content":"欢迎#{查看说明}{\"https://www.bilibili.com/notice\"}"}
                """#
            }
            return #"{"code":0,"data":{"system_notify_list":[\#(rows.joined(separator: ","))]}}"#
        case "/x/msgfeed/reply", "/x/msgfeed/at", "/x/msgfeed/like":
            XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://message.bilibili.com/")
            if params["id"] != nil {
                XCTAssertEqual(params["id"], "321")
                XCTAssertEqual(params[url.lastPathComponent + "_time"], "123")
                return #"{"code":0,"data":{"cursor":{"is_end":true},"items":null}}"#
            }
            return """
            {"code":0,"data":{"cursor":{"id":"321","time":123,"is_end":0},"items":[null,
                {"id":1,"user":{"mid":10,"nickname":"用户","avatar":"//i0.hdslb.com/a"},
                 "reply_time":456,"item":{"source_content":"收到","target_reply_content":"原话",
                 "uri":"//www.bilibili.com/video/BV1BAUYzFE5e/#reply1"}}]}}
            """
        case "/session_svr/v1/session_svr/get_sessions":
            XCTAssertEqual(params["end_ts"], "0")
            XCTAssertEqual(url.host, "api.vc.bilibili.com")
            return """
            {"code":0,"data":{"has_more":1,"session_list":[
              {"talker_id":"21","session_type":1,"session_ts":55,"unread_count":"2","last_msg":{"msg_type":1,"content":{"content":"私信"}}},
              {"talker_id":21,"session_ts":54,"last_msg":{}},
              {"talker_id":23,"session_type":2,"session_ts":53,"last_msg":{}},
              {"talker_id":24,"session_type":1,"system_msg_type":1,"session_ts":"52","last_msg":{}}]}}
            """
        case "/account/v1/user/cards":
            XCTAssertEqual(params["uids"], "21")
            return #"{"code":0,"data":[{"mid":"21","name":"收件人"}]}"#
        case "/svr_sync/v1/svr_sync/fetch_session_msgs":
            XCTAssertEqual(params["talker_id"], "21")
            XCTAssertEqual(params["end_seqno"], "44")
            return #"""
            {"code":0,"data":{"has_more":"1","messages":[
                {"msg_seqno":43,"sender_uid":21,"receiver_id":42,"msg_type":1,"content":"{\"content\":\"内容\"}"},
                {"msg_seqno":42,"sender_uid":42,"receiver_id":21,"msg_type":2,"content":{"url":"//i0.hdslb.com/test.png"}},
                {"msg_seqno":42,"sender_uid":42,"receiver_id":21,"msg_type":2},
                {"msg_seqno":41,"sender_uid":81,"receiver_id":42,"msg_type":1},
                {"msg_seqno":"40","sender_uid":"21","receiver_id":42,"msg_type":5,"content":"1"}]}}
            """#
        case "/x/msgfeed/unread":
            if request.value(forHTTPHeaderField: "Cookie")?.contains("testOffline=1") == true {
                return #"{"code":-500}"#
            }
            let chat = request.value(forHTTPHeaderField: "Cookie")?.contains("testRead=1") == true ? 0 : 1
            return #"{"code":0,"data":{"at":"0","reply":0,"like":0,"chat":\#(chat),"sys_msg":0}}"#
        case "/x/relation/tags":
            return #"{"code":0,"data":[{"tagid":"7","name":"音乐"}]}"#
        case "/x/relation/tag":
            XCTAssertEqual(params["tagid"], "7")
            XCTAssertEqual(params["mid"], "42")
            XCTAssertEqual(params["pn"], "2")
            return #"{"code":0,"data":[{"mid":25,"uname":"A"}]}"#
        case "/x/relation/followings", "/x/relation/followers":
            XCTAssertEqual(params["vmid"], "42")
            XCTAssertNil(params["tagid"])
            return #"{"code":0,"data":{"total":51,"list":[{"mid":"26","uname":"B"}]}}"#
        case "/x/relation":
            XCTAssertEqual(params["fid"], "25")
            return #"{"code":0,"data":{"attribute":6}}"#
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
    func testAccountOverviewRefreshAndRetry() async throws {
        let client = makeClient()
        let overview = AccountOverview(client: client)
        await overview.refresh(includeCounts: false)
        XCTAssertEqual(overview.bio, "个人签名")
        XCTAssertNil(overview.counts)
        XCTAssertTrue(overview.hasUnread)

        await overview.refresh(includeCounts: true)
        let totals = try XCTUnwrap(overview.counts)
        XCTAssertEqual(totals.moments, 0)
        XCTAssertEqual(totals.following, 327)
        XCTAssertEqual(totals.fans, 10234)

        client.api.cookies.merge(["testOffline": "1"])
        await overview.refresh(includeCounts: true)
        XCTAssertTrue(overview.countsUnavailable)
        XCTAssertEqual(overview.counts, totals)
        XCTAssertTrue(overview.hasUnread)
        let empty = AccountOverview(client: client)
        await empty.refreshCounts()
        XCTAssertTrue(empty.countsUnavailable)
        XCTAssertNil(empty.counts)

        client.api.cookies.merge(["testOffline": "0", "testRead": "1"])
        await empty.refreshCounts()
        XCTAssertFalse(empty.countsUnavailable)
        XCTAssertEqual(empty.counts, totals)
        await overview.refreshUnread()
        XCTAssertFalse(overview.hasUnread)
    }

    @MainActor
    func testOverviewIsScopedToOneSession() async {
        let client = makeClient()
        let first = AccountOverview(client: client)
        client.setCurrentUser(BiliUser(id: 77, name: "second", avatarURL: nil, level: 2, vipStatus: false))
        await first.refresh(includeCounts: true)
        XCTAssertNil(first.bio)
        XCTAssertNil(first.counts)
        XCTAssertFalse(first.hasUnread)
        await client.logout()
        let guest = AccountOverview(client: client)
        await guest.refresh(includeCounts: true)
        XCTAssertNil(guest.counts)
        XCTAssertFalse(guest.hasUnread)
        XCTAssertFalse(guest.countsUnavailable)
    }

    func testInboxPagingUsesEachCategoryTimestamp() async throws {
        let client = makeClient()
        for category in [InboxCategory.reply, .at, .like] {
            let page = try await client.notices(category, account: 42)
            XCTAssertEqual(page.notices.count, 1)
            let item = try XCTUnwrap(page.notices.first)
            XCTAssertEqual(item.author.name, "用户")
            XCTAssertEqual(item.text, "收到")
            XCTAssertEqual(item.quote, "原话")
            XCTAssertEqual(item.link.flatMap { VideoLink.parse($0.absoluteString) }, "BV1BAUYzFE5e")
            let next = try await client.notices(category, after: XCTUnwrap(page.next), account: 42)
            XCTAssertNil(next.next)
            XCTAssertTrue(next.notices.isEmpty)
        }
    }

    func testLikesCombineLatestAndTotalAndRejectExternalLinks() throws {
        let data = Data("""
        {"latest":{"items":[{"id":"2","users":[{"mid":"4","nickname":"甲"}],"counts":3,
         "like_time":"55","item":{"desc":"原文","uri":"https://bilibili.com.example.org/"}}]},
         "total":{"items":[{"id":2},{"id":1,"item":{"uri":"file:///tmp/file"}}],"cursor":{"id":1,"time":28,"is_end":1}}}
        """.utf8)
        let page = try JSONDecoder().decode(NoticePage.self, from: data)
        XCTAssertNil(page.next)
        XCTAssertEqual(page.notices.map(\.id), [2, 1])
        XCTAssertEqual(page.notices.first?.author.id, 4)
        XCTAssertEqual(page.notices.first?.count, 3)
        XCTAssertEqual(page.notices.first?.source, "原文")
        XCTAssertTrue(page.notices.allSatisfy { $0.link == nil })
    }

    func testDirectSessionsAndHistory() async throws {
        let client = makeClient()
        let page = try await client.chatSessions(account: 42)
        XCTAssertEqual(page.next, 52)
        XCTAssertEqual(page.sessions.map(\.id), [21])
        XCTAssertEqual(page.sessions.first?.author.name, "收件人")
        XCTAssertEqual(page.sessions.first?.unread, 2)
        XCTAssertEqual(page.sessions.first?.last?.text, "私信")
        let history = try await client.chatHistory(with: 21, before: 44, account: 42)
        XCTAssertEqual(history.before, 40)
        XCTAssertEqual(history.messages.map(\.id), [40, 42, 43])
        XCTAssertEqual(history.messages.first?.text, "已撤回一条消息")
        XCTAssertEqual(history.messages.last?.text, "内容")
        XCTAssertEqual(history.messages.compactMap(\.image).first?.scheme, "https")
    }

    func testPrivateSendAndAckUseValidatedAccount() async throws {
        let client = makeClient()
        let text = "你好 & +\n\"测试\""
        try await client.sendChat(text, to: 21, account: 42)
        try await client.readChat(with: 21, through: 43, account: 42)
        client.api.cookies.merge(["blocked": "1"])
        do {
            try await client.sendChat(text, to: 21, account: 42)
            XCTFail("应传递服务端错误")
        } catch BiliError.api(let code, _) { XCTAssertEqual(code, 21026) }
        client.api.cookies.merge(["DedeUserID": "7"])
        do {
            try await client.sendChat(text, to: 21, account: 42)
            XCTFail("账号不一致应拒绝发送")
        } catch BiliError.expired {}
        await client.logout()
        do {
            try await client.readChat(with: 21, through: 43, account: 42)
            XCTFail("退出后不应写入回执")
        } catch BiliError.expired {}
    }

    func testSystemNotificationBodyAndOpaquePagination() async throws {
        let client = makeClient()
        let page = try await client.notices(.system, account: 42)
        XCTAssertEqual(page.notices.count, 20)
        XCTAssertEqual(page.notices.first?.text, "欢迎查看说明")
        XCTAssertEqual(page.notices.first?.link?.absoluteString, "https://www.bilibili.com/notice")
        let next = try await client.notices(.system, after: XCTUnwrap(page.next), account: 42)
        XCTAssertNil(next.next)
        XCTAssertTrue(next.notices.isEmpty)
    }

    func testMessageBadgeUsesInboxCategories() throws {
        for kind in ["at", "like", "reply", "chat", "sys_msg"] {
            let data = Data(#"{"\#(kind)":"3","up":0}"#.utf8)
            let unread = try JSONDecoder().decode(MessageUnread.self, from: data)
            XCTAssertTrue(unread.hasUnread)
            XCTAssertEqual(unread.counts[try XCTUnwrap(InboxCategory(rawValue: kind))], 3)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(MessageUnread.self, from: Data("{}".utf8)))
    }

    @MainActor
    func testCoinWithLikeAndTripleReconciliation() async throws {
        let reactions = VideoReactions(client: makeClient())
        await reactions.load(try video(105))
        await reactions.sendCoins(1, alsoLike: true)
        XCTAssertTrue(reactions.liked)
        XCTAssertEqual(reactions.coins, 1)
        await reactions.load(try video(106))
        await reactions.triple()
        XCTAssertNotNil(reactions.actionError)
        XCTAssertFalse(reactions.liked)
        XCTAssertEqual(reactions.coins, 0)
    }

    func testContactsAndGroups() async throws {
        let client = makeClient()
        let groups = try await client.followGroups()
        XCTAssertEqual(groups.first?.id, 7)
        let selected = try await client.contacts(fans: false, group: groups.first?.id, page: 2)
        XCTAssertEqual(selected.users.first?.id, 25)
        XCTAssertFalse(selected.more)
        let follows = try await client.isFollowing(25)
        XCTAssertTrue(follows)
        let users = try await client.contacts(fans: false, group: nil, page: 1)
        XCTAssertTrue(users.more)
        let fans = try await client.contacts(fans: true, group: 7, page: 2)
        XCTAssertEqual(fans.users.first?.name, "B")
        XCTAssertFalse(fans.more)
    }

    func testSocialWritesAreAccountScoped() async throws {
        let client = makeClient()
        let target = CommentTarget(200, type: 17)
        try await client.postComment("你好&+", target: target, root: 32, parent: 33, account: 42)
        try await client.likeComment(34, target: target, like: true, account: 42)
        try await client.follow(22, enabled: false, account: 42)
        try await client.likeMoment("970000000000000000", like: false, account: 42)
        let json = #"{"bvid":"BV1xx411c7mD","aid":18,"pages":[{"cid":19,"duration":30,"part":"1"}]}"#
        let detail = try JSONDecoder().decode(ViewDTO.self, from: Data(json.utf8)).detail
        try await client.sendDanmaku("弹幕测试", video: detail, cid: 19, seconds: 1.5, mode: 5, size: 18, color: 0xff0000, account: 42)
        do {
            try await client.follow(22, enabled: false, account: 43)
            XCTFail("Must reject a stale session")
        } catch BiliError.expired {}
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
