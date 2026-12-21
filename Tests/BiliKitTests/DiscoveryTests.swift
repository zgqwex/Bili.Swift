import XCTest
@testable import BiliKit

final class DiscoveryTests: XCTestCase {
    func testFollowingMixedTypesAndUnknownEntries() throws {
        let json = #"""
        {"code":0,"data":{"has_more":1,"offset":1234567890123456789,"items":[
          {"modules":{"module_author":{"name":"作者","pub_ts":"1700000000","face":"//example.org/u"},
            "module_dynamic":{"major":{"archive":{"bvid":"BV1xx411c7mD","title":"视频","cover":"//example.org/v",
              "duration_text":"2:15","stat":{"play":"2.4万","danmaku":52}}}}}},
          null,{"modules":{"module_dynamic":{"major":{"draw":{}}}}},{"modules":false},
          {"modules":{"module_author":{"pub_ts":1700000000},
            "module_dynamic":{"major":{"archive":{"bvid":"BV1BAUYzFE5e","stat":{"play":123,"danmaku":"4"}}}}}}
        ]}}
        """#
        let envelope = try JSONDecoder().decode(BiliEnvelope<FollowingDTO>.self, from: Data(json.utf8))
        let data = try XCTUnwrap(envelope.data)
        XCTAssertTrue(data.hasMore)
        XCTAssertEqual(data.offset, "1234567890123456789")
        XCTAssertEqual(data.cards.map(\.id), ["BV1xx411c7mD", "BV1BAUYzFE5e"])
        XCTAssertEqual(data.cards.map(\.publishText), Array(repeating: TextFormat.relativeTime(1700000000), count: 2))
        XCTAssertEqual(data.cards.map(\.playCountText), ["2.4万", "123"])
        XCTAssertEqual(data.cards.map(\.danmakuCountText), ["52", "4"])
        XCTAssertEqual(data.cards.first?.coverURL?.scheme, "https")
        XCTAssertEqual(data.cards.first?.authorName, "作者")
    }

    func testFollowingEmptyAndMalformedResponsesAreDistinct() throws {
        let decoder = JSONDecoder()
        let empty = try decoder.decode(FollowingDTO.self, from: Data(#"{"items":null,"has_more":false,"offset":""}"#.utf8))
        XCTAssertTrue(empty.cards.isEmpty)
        XCTAssertNil(empty.offset)
        XCTAssertFalse(empty.hasMore)
        let malformed = Data(#"{"code":0,"data":{"items":"broken"}}"#.utf8)
        XCTAssertThrowsError(try decoder.decode(BiliEnvelope<FollowingDTO>.self, from: malformed))
        let rejected = Data(#"{"code":-101,"data":"not logged in"}"#.utf8)
        XCTAssertEqual(try decoder.decode(BiliEnvelope<FollowingDTO>.self, from: rejected).code, -101)
    }

    func testParsing() throws {
        let id = "BV1xx411c7mD"
        XCTAssertEqual(VideoLink.parse(" bv1xx411c7mD "), id)
        XCTAssertEqual(VideoLink.parse("https://www.bilibili.com/video/\(id)/?p=2"), id)
        XCTAssertNil(VideoLink.parse("https://other.com/video/\(id)"))
        XCTAssertNil(VideoLink.parse("BV1xx411c7mD 教程"))
        let json = #"{"numPages":"2","result":[{"title":"<em class=\"keyword\">剪辑</em> &amp; 特效","bvid":"BV1xx411c7mD","pic":"//i0.hdslb.com/x.jpg","duration":"03:02","play":"12500","video_review":3},{}]}"#
        let dto = try JSONDecoder().decode(SearchDTO.self, from: Data(json.utf8))
        XCTAssertEqual(dto.pages, 2)
        XCTAssertEqual(dto.cards.count, 1)
        XCTAssertEqual(dto.cards.first?.coverURL?.scheme, "https")
        XCTAssertEqual(dto.cards.first?.title, "剪辑 & 特效")
        XCTAssertEqual(dto.cards.first?.playCountText, "1.2万")
        XCTAssertEqual(dto.cards.first?.durationText, "03:02")
    }

    func testDiscoveryLive() async throws {
        let client = BiliClient(persistent: false)
        var globalChart: [String] = []
        for feed in [VideoFeed.popular, .recommended, .ranking(region: 0), .ranking(region: 1005), .classics, .search("剪辑", .relevance)] {
            do {
                let result = try await client.videos(in: feed)
                if feed == .ranking(region: 0) { globalChart = result.cards.map(\.id) }
                if feed == .ranking(region: 1005) { XCTAssertNotEqual(result.cards.map(\.id), globalChart) }
                XCTAssertFalse(result.cards.isEmpty, "\(feed)")
                if case .ranking = feed { XCTAssertFalse(result.hasMore) }
            } catch {
                XCTFail("\(feed) \(error)")
            }
        }
    }
}
