import XCTest
@testable import BiliKit
import BiliDanmaku

final class FeatureTests: XCTestCase {
    func testSeasonQueueKeepsOrderAndIgnoresDuplicates() throws {
        let source = """
        {"title":"示例合集","sections":[{"episodes":[
            {"bvid":"BV1xx411c7mD","title":"第一集","arc":{"pic":"//i0.hdslb.com/a.jpg"}},
            {"bvid":"BV1xx411c7mD","title":"重复"},
            {"bvid":"","title":"无效"}]},
            {"episodes":[{"bvid":"BV1BAUYzFE5e","title":"第二集"}]}]}
        """
        let queue = try JSONDecoder().decode(SeasonDTO.self, from: Data(source.utf8)).queue
        XCTAssertEqual(queue.videos.map(\.title), ["第一集","第二集"])
        XCTAssertEqual(queue.neighbor(of: "BV1xx411c7mD", offset: 1)?.id, "BV1BAUYzFE5e")
        XCTAssertNil(queue.neighbor(of: "BV1xx411c7mD", offset: -1))
        XCTAssertNil(queue.neighbor(of: "BV1BAUYzFE5e", offset: 1))
    }

    func testCaptionTimelineHandlesOverlapsAndReverseSeek() throws {
        let data = """
        {"body":[{"content":"B","from":"1.0","to":2},{"content":"A","from":0,"to":3},
                 {"content":"bad","from":1,"to":0},{"content":"C","from":4,"to":5}]}
        """
        let captions = SubtitleTimeline(try JSONDecoder().decode(SubtitleDocument.self, from: Data(data.utf8)))
        XCTAssertEqual(captions.text(at: 1), "A\nB")
        XCTAssertEqual(captions.text(at: 2), "A")
        XCTAssertEqual(captions.text(at: 3), "")
        XCTAssertEqual(captions.text(at: 4.8), "C")
        XCTAssertEqual(captions.text(at: 0), "A")
        XCTAssertEqual(captions.text(at: -1), "")
    }

    func testCommentTargetsUseServerIDs() throws {
        let source = """
        {"id_str":"99999999999999999","basic":{"comment_id_str":"12345","comment_type":11},
         "modules":{"module_stat":{"like":{"status":true,"count":7}}}}
        """
        let moment = try JSONDecoder().decode(Moment.self, from: Data(source.utf8))
        XCTAssertEqual(moment.target, CommentTarget(12345, type: 11))
        XCTAssertTrue(moment.liked)
        XCTAssertEqual(moment.likeCount, 7)
        let reply = try JSONDecoder().decode(ReplyDTO.self, from: Data(#"{"rpid":88,"mid":"700","action":1}"#.utf8))
        XCTAssertEqual(reply.comment.user.mid, 700)
        XCTAssertTrue(reply.comment.liked)
    }

    func testSearchRoutesAndTaxonomy() throws {
        let json = #"{"numPages":1,"result":[{"mid":"13","uname":"<em>甲</em>","season_id":35,"roomid":42,"id":11}]}"#
        let row = try XCTUnwrap(JSONDecoder().decode(SearchPage.self, from: Data(json.utf8)).result?.first)
        XCTAssertEqual(row.entry(.bili_user)?.title, "甲")
        XCTAssertEqual(row.entry(.live_room)?.destination.absoluteString, "https://live.bilibili.com/42")
        XCTAssertEqual(row.entry(.media_bangumi)?.destination.lastPathComponent, "ss35")
        XCTAssertEqual(row.entry(.article)?.destination.lastPathComponent, "cv11")
        XCTAssertEqual(Set(VideoChannel.all.map(\.id)).count, VideoChannel.all.count)
        XCTAssertTrue(VideoChannel.all.contains { $0.id == 1005 && $0.children.contains { $0.id == 2037 } })
    }

    func testSearchLimitIsNotAnEmptyList() {
        let limited = Data(#"{"v_voucher":"request-verification"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SearchDTO.self, from: limited))
        XCTAssertThrowsError(try JSONDecoder().decode(SearchPage.self, from: limited))
    }

    func testSubtitleTracksRetainLanguagesAndFilterUntrustedURLs() throws {
        let source = """
        {"subtitle":{"subtitles":[
          {"lan":"en","lan_doc":"英语","subtitle_url":"//i0.hdslb.com/en.json"},
          {"lan":"zh","lan_doc":"中文","subtitle_url":"//i0.hdslb.com/zh.json"},
          {"lan":"de","subtitle_url":"https://invalid.test/file.json"}
        ]}}
        """
        let metadata = try JSONDecoder().decode(PlayerMetadata.self, from: Data(source.utf8))
        XCTAssertEqual(metadata.tracks.map(\.title), ["中文", "英语"])
        XCTAssertEqual(metadata.subtitleURL?.lastPathComponent, "zh.json")
    }

    func testDanmakuOptionsAffectScheduling() {
        let items = [DanmakuItem.Mode.scroll, .top, .bottom].enumerated().map { index, mode in
            DanmakuItem(id: Int64(index), timeMs: 0, text: "测试", color: 0xffffff, mode: mode, fontSize: 25)
        }
        func layout(_ style: DanmakuStyle) -> DanmakuLayout {
            DanmakuLayoutEngine.build(items: items, viewWidth: 640, viewHeight: 360, fontScale: 1, style: style)
        }
        XCTAssertEqual(layout(.init(scrolling: false)).moving.count, 0)
        XCTAssertEqual(layout(.init(top: false)).fixed.map(\.id), [2])
        XCTAssertEqual(layout(.init(bottom: false)).fixed.map(\.id), [1])
        XCTAssertLessThan(layout(.init(speed: 2)).maxTravelSeconds, layout(.init()).maxTravelSeconds)
    }
}
