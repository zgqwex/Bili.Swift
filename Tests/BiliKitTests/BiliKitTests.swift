import XCTest
@testable import BiliKit

/// 打真实 B 站接口的集成测试（大部分无需登录）。
final class BiliKitTests: XCTestCase {

    var client: BiliClient!

    override func setUp() {
        super.setUp()
        // @testable 可用 internal init；每例独立实例，避免游标/cookie 互相污染
        client = BiliClient(persistent: false)
    }

    // MARK: - 登录

    func testStartQRLogin() async throws {
        let session = try await client.startQRLogin()
        XCTAssertFalse(session.url.isEmpty, "二维码内容 URL 不能为空")
        XCTAssertFalse(session.qrcodeKey.isEmpty, "qrcode_key 不能为空")
        XCTAssertTrue(session.url.contains("qrcode_key="), "url 应内含 qrcode_key")
    }

    func testPollQRLoginWaiting() async throws {
        let session = try await client.startQRLogin()
        // 刚生成、无人扫码 → 86101 等待扫码
        let state = try await client.pollQRLogin(session.qrcodeKey)
        XCTAssertEqual(state, .waiting)
    }

    func testRestoreSessionGuest() async throws {
        // 无持久化 cookie：restoreSession 应安然返回、保持未登录
        await client.restoreSession()
        XCTAssertNil(client.currentUser)
        XCTAssertFalse(client.isLoggedIn)
    }

    // MARK: - 推荐流

    func testRecommendFeedRefresh() async throws {
        let cards = try await client.recommendFeed(refresh: true)
        XCTAssertFalse(cards.isEmpty, "刷新推荐流不应为空")
        let first = try XCTUnwrap(cards.first)
        XCTAssertFalse(first.id.isEmpty, "bvid 不能为空")
        XCTAssertFalse(first.title.isEmpty, "标题不能为空")
        XCTAssertFalse(first.durationText.isEmpty, "时长文本不能为空")
        XCTAssertFalse(first.playCountText.isEmpty, "播放数文本不能为空")
        // 计数格式抽样：纯数字或 X.X万/X.X亿
        XCTAssertTrue(first.playCountText.range(of: #"^\d+(\.\d+[万亿])?$"#, options: .regularExpression) != nil,
                      "播放数格式不对：\(first.playCountText)")
    }

    func testRecommendFeedLoadMore() async throws {
        _ = try await client.recommendFeed(refresh: true)
        let more = try await client.recommendFeed(refresh: false)
        XCTAssertFalse(more.isEmpty, "加载更多不应为空")
    }

    // MARK: - 视频详情 / 取流 / 弹幕 / 评论

    /// 用 feed 第一个 bvid 串起后续接口。
    private func feedFirst() async throws -> (bvid: String, card: VideoCard) {
        let cards = try await client.recommendFeed(refresh: true)
        let first = try XCTUnwrap(cards.first)
        return (first.id, first)
    }

    func testVideoDetail() async throws {
        let (bvid, _) = try await feedFirst()
        let detail = try await client.videoDetail(bvid: bvid)
        XCTAssertEqual(detail.bvid, bvid)
        XCTAssertGreaterThan(detail.aid, 0, "aid 应为正数")
        XCTAssertFalse(detail.title.isEmpty)
        XCTAssertFalse(detail.pages.isEmpty, "至少一个分 P")
        XCTAssertGreaterThan(try XCTUnwrap(detail.pages.first).id, 0, "cid 应为正数")
        XCTAssertFalse(detail.authorName.isEmpty)
    }

    func testPlayInfo() async throws {
        let (bvid, _) = try await feedFirst()
        let detail = try await client.videoDetail(bvid: bvid)
        let cid = try XCTUnwrap(detail.pages.first).id
        let info = try await client.playInfo(bvid: bvid, cid: cid, preferredQuality: nil)
        XCTAssertFalse(info.videoStreams.isEmpty, "应有视频流（游客可取 480P 以下）")
        XCTAssertFalse(info.qualities.isEmpty, "应有可选画质")
        // 按带宽降序
        let bandwidths = info.videoStreams.map(\.bandwidth)
        XCTAssertEqual(bandwidths, bandwidths.sorted(by: >))
    }

    func testDanmakuSegments() async throws {
        let (bvid, _) = try await feedFirst()
        let detail = try await client.videoDetail(bvid: bvid)
        let page = try XCTUnwrap(detail.pages.first)
        let segments = try await client.danmakuSegments(cid: page.id, durationSeconds: page.durationSeconds)
        XCTAssertFalse(segments.isEmpty, "至少 1 段")
        XCTAssertTrue(segments.contains { !$0.isEmpty }, "应有非空 protobuf 字节")
    }

    func testComments() async throws {
        let (bvid, _) = try await feedFirst()
        let detail = try await client.videoDetail(bvid: bvid)
        let page = try await client.comments(oid: detail.aid, page: 1, byHot: true)
        XCTAssertFalse(page.comments.isEmpty, "热评不应为空")
        let first = try XCTUnwrap(page.comments.first)
        XCTAssertFalse(first.user.name.isEmpty)
        XCTAssertFalse(first.content.isEmpty)
    }

    // MARK: - 格式化

    func testCountFormat() {
        XCTAssertEqual(TextFormat.count(1234), "1234")
        XCTAssertEqual(TextFormat.count(12345), "1.2万")
        XCTAssertEqual(TextFormat.count(12345678), "1234.5万")
    }

    func testDurationFormat() {
        XCTAssertEqual(TextFormat.durationText(seconds: 125), "2:05")
        XCTAssertEqual(TextFormat.durationText(seconds: 3725), "1:02:05")
        XCTAssertEqual(TextFormat.durationText(seconds: 0, raw: "12:34"), "12:34")
    }

    // MARK: - 进度上报（未登录应抛 notLoggedIn）

    func testReportProgressRequiresLogin() async {
        do {
            try await client.reportProgress(aid: 1, cid: 1, progressSeconds: 10)
            XCTFail("未登录应抛 notLoggedIn")
        } catch let error as BiliError {
            guard case .notLoggedIn = error else {
                return XCTFail("期望 notLoggedIn，实际 \(error)")
            }
        } catch {
            XCTFail("期望 notLoggedIn，实际 \(error)")
        }
    }
}
