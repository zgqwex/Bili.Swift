import XCTest
@testable import BiliPlayer
@testable import BiliKit

final class PlaybackTests: XCTestCase {
    private func qualityResponse() throws -> PlayInfoDTO {
        try JSONDecoder().decode(PlayInfoDTO.self, from: Data("""
        {"accept_quality":[120,116,112,80,64,32],"accept_description":["4K","60帧","高码率","1080P","720P","480P"],
        "support_formats":[{"quality":"116","need_vip":1},{"quality":80,"need_login":"1"}]}
        """.utf8))
    }

    func testRegularAccountOnlyLocksMissingPremiumTracks() throws {
        let user = BiliUser(id: 12, name: "普通用户", avatarURL: nil, level: 1, vipStatus: false)
        let ordinary = try qualityResponse().menuOptions(playable: [80, 64, 32], dash: true, user: user)
        XCTAssertEqual(ordinary.map(\.restriction), [.premium, .premium, .premium, nil, nil, nil])
        let sample = try qualityResponse().menuOptions(playable: [120, 116, 112, 80, 64, 32], dash: true, user: user)
        XCTAssertTrue(sample.allSatisfy { $0.restriction == nil })
    }

    func testMissingTracksForGuestAndPremiumMember() throws {
        let member = BiliUser(id: 13, name: "大会员", avatarURL: nil, level: 1, vipStatus: true)
        let options = try qualityResponse().menuOptions(playable: [80, 64, 32], dash: true, user: member)
        XCTAssertEqual(options.map(\.restriction), [.unavailable, .unavailable, .unavailable, nil, nil, nil])
        let guest = try qualityResponse().menuOptions(playable: [32], dash: true, user: nil)
        XCTAssertEqual(guest.map(\.restriction), [.premium, .premium, .premium, .signIn, .signIn, nil])
    }

    func testSingleMP4DoesNotLockOtherFormatsJustBecauseTheyAreAbsent() throws {
        let options = try qualityResponse().menuOptions(playable: [64], dash: false, user: nil)
        XCTAssertEqual(options.map(\.restriction), [nil, .premium, nil, .signIn, nil, nil])
    }

    func testStartupRequiresContiguousBufferOrEndOfFile() {
        XCTAssertFalse(StartupBuffer.ready(buffered: 0, position: 0, duration: 0, fullyCached: false))
        XCTAssertFalse(StartupBuffer.ready(buffered: 0.2, position: 35, duration: 200, fullyCached: false))
        XCTAssertTrue(StartupBuffer.ready(buffered: 1.25, position: 35, duration: 200, fullyCached: false))
        XCTAssertTrue(StartupBuffer.ready(buffered: 0.75, position: 35, duration: 35.75, fullyCached: false))
        XCTAssertTrue(StartupBuffer.ready(buffered: 0, position: 0, duration: 0.3, fullyCached: true))
        XCTAssertFalse(StartupBuffer.ready(buffered: .nan, position: 35, duration: 200, fullyCached: false))
    }

    func testPreferredVideoRespectsQualityBeforeCodec() throws {
        func track(_ qn: Int, _ codec: String, _ bandwidth: Int) -> StreamURL {
            StreamURL(url: URL(string: "https://example.com/stream")!, bandwidth: bandwidth, codecs: codec,
                      qualityID: qn, qualityLabel: String(qn), width: 0, height: 0)
        }
        let info = PlayInfo(videoStreams: [
            track(120, "hvc1.1", 7000), track(80, "avc1.64", 4000),
            track(80, "hev1.1", 3500), track(64, "av01.0", 900)
        ], audioStreams: [], qualities: [])
        XCTAssertEqual(info.preferredVideo(quality: nil, codec: .automatic)?.qualityID, 120)
        XCTAssertEqual(info.preferredVideo(quality: 80, codec: .hevc)?.codecs, "hev1.1")
        XCTAssertEqual(info.preferredVideo(quality: 116, codec: .av1)?.qualityID, 80)
        XCTAssertEqual(info.preferredVideo(quality: 32, codec: .avc)?.qualityID, 64)
        XCTAssertEqual(info.preferredVideo(quality: 120, codec: .avc)?.qualityID, 120)
        XCTAssertNil(PlayInfo(videoStreams: [], audioStreams: [], qualities: []).preferredVideo(quality: nil, codec: .automatic))
    }

    @MainActor
    func testLocalLibraryPersistsAndSeparatesAccounts() async throws {
        let suite = "BiliSwift.Tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LocalLibrary(defaults: defaults)
        let card = VideoCard(id: "BV1xx411c7mD", title: "测试", coverURL: nil, authorName: "UP", authorAvatarURL: nil,
                             durationText: "1:30", playCountText: "8", danmakuCountText: "2")
        let part = VideoPage(id: 2026, index: 3, title: "第三集", durationSeconds: 90)
        library.toggle(card, in: .favorites)
        library.toggle(card, in: .later)
        library.remember(card, page: part, seconds: 30, duration: 90)
        let restored = LocalLibrary(defaults: defaults)
        XCTAssertEqual(restored.cards(.favorites), [card])
        XCTAssertEqual(restored.record(for: card.id)?.resumeSeconds, 30)
        XCTAssertEqual(restored.record(for: card.id)?.cid, 2026)
        XCTAssertTrue(LocalLibrary(userID: 8, defaults: defaults).cards(.later).isEmpty)
        restored.remember(card, page: part, seconds: 89, duration: 90)
        XCTAssertEqual(restored.cards(.history).count, 1)
        XCTAssertNil(restored.record(for: card.id)?.resumeSeconds)
        restored.clearHistory()
        XCTAssertTrue(restored.cards(.history).isEmpty)
        XCTAssertEqual(restored.cards(.later), [card])
    }

    /// Muted integration test, isolated from the application's login and history.
    @MainActor
    func testSystemPlayerLoadsAndSeeks() async throws {
        let api = BiliClient(persistent: false)
        let detail = try await api.videoDetail(bvid: "BV1xx411c7mD")
        let page = try XCTUnwrap(detail.pages.first)
        let info = try await api.playInfo(bvid: detail.bvid, cid: page.id, preferredQuality: nil, progressive: true)
        let video = try XCTUnwrap(info.videoStreams.first)
        let session = PlayerSession(preferSystem: true)
        defer { session.shutdown() }
        XCTAssertTrue(session.usesSystemPlayer)
        XCTAssertNil(session.currentFrame())
        let engine = session.engine
        engine.setVolume(0)
        session.play(videoURL: video.url, audioURL: nil, startSeconds: 10)
        let hasPicture = try await session.waitForPlayback(timeout: .seconds(18))
        XCTAssertTrue(hasPicture, "应同时有可显示的画面和前进的播放时间")
        for _ in 0..<10 {
            if engine.timePos > 10.3 || engine.lastError != nil { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertNil(engine.lastError)
        XCTAssertTrue(engine.isFileLoaded)
        XCTAssertGreaterThan(engine.timePos, 10.3)
        engine.pause()
        let frame = try XCTUnwrap(session.currentFrame())
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertGreaterThan(frame.height, 0)
        engine.seek(to: 35)
        for _ in 0..<30 {
            if abs(engine.timePos - 35) < 1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(engine.timePos, 35, accuracy: 1)
        XCTAssertTrue(engine.isPaused)
    }
}
