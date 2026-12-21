import Foundation
import XCTest
@testable import BiliKit

final class CreatorTests: XCTestCase {
    func testProfileUsesUploaderIDAndCounts() throws {
        XCTAssertNil(CreatorProfile.url(for: 0))
        XCTAssertNil(CreatorProfile.url(for: -1))
        XCTAssertEqual(CreatorProfile.url(for: 5_123_456_789)?.absoluteString, "https://space.bilibili.com/5123456789")
        let data = Data(#"{"card":{"sign":"  个人简介\n"},"follower":"123","archive_count":42}"#.utf8)
        let profile = try JSONDecoder().decode(CreatorProfile.self, from: data)
        XCTAssertEqual(profile.bio, "个人简介")
        XCTAssertEqual(profile.followers, "123")
        XCTAssertEqual(profile.uploads, 42)
    }

    func testUploadsUseRealBVAndPageBoundary() throws {
        func page(_ index: Int) throws -> VideoResults {
            let data = Data(#"""
            {"page":{"count":"60","pn":\#(index),"ps":30},"list":{"vlist":[null,{"aid":12},
             {"bvid":"BV1xx411c7mD","aid":"87","title":"投稿","pic":"//example.com/cover",
              "length":"03:09","author":"作者","play":200}]}}
            """#.utf8)
            return try JSONDecoder().decode(CreatorUploads.self, from: data).videos
        }
        let first = try page(1)
        XCTAssertTrue(first.hasMore)
        XCTAssertEqual(first.cards.map(\.id), ["BV1xx411c7mD"])
        XCTAssertEqual(first.cards.first?.coverURL?.scheme, "https")
        XCTAssertEqual(first.cards.first?.durationText, "03:09")
        XCTAssertEqual(first.cards.first?.aid, 87)
        XCTAssertFalse(try page(2).hasMore)
    }
}
