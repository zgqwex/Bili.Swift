import AppKit
import BiliDanmaku
import BiliPlayer
import XCTest
@testable import BiliKit

final class PlayerRegressionTests: XCTestCase {
    func testBoostRequiresExtraStepPastFullVolume() {
        func step(_ value: Double, up: Bool = true, system: Bool = false) -> Double {
            PlaybackVolume.stepped(from: value, increasing: up, systemPlayer: system)
        }
        XCTAssertEqual(step(98), 100)
        XCTAssertEqual(step(100), 105)
        XCTAssertEqual(step(150), 150)
        XCTAssertEqual(step(148), 150)
        XCTAssertEqual(step(103, up: false), 100)
        XCTAssertEqual(step(100, up: false), 95)
        XCTAssertEqual(step(1, up: false), 0)
        XCTAssertEqual(step(100, system: true), 100)
        XCTAssertEqual(step(140, up: false, system: true), 95)
    }

    func testDASHMirrorsPreferStandardHTTPSAndKeepSignedQueries() throws {
        let data = Data(#"""
        {
          "base_url": "https://edge.example:4483/video",
          "backup_url": ["https://cdn.example/video?k=ab%2Bcd&x=1", "//cdn2.example/video"],
          "backupUrl": ["https://cdn.example/video?k=ab%2Bcd&x=1", "file:///invalid"]
        }
        """#.utf8)
        let track = try JSONDecoder().decode(DashItemDTO.self, from: data)
        XCTAssertEqual(track.urls.map(\.absoluteString), [
            "https://cdn.example/video?k=ab%2Bcd&x=1", "https://cdn2.example/video", "https://edge.example:4483/video"
        ])
    }

    func testRecoverAudioAndProgressiveMirrorsWithoutUsablePrimary() throws {
        let audio = Data(#"{"baseUrl":"","backupUrl":["http://cdn.example/audio"]}"#.utf8)
        let mp4 = Data(#"{"url":"invalid","backup_url":["//cdn.example/video.mp4"]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(DashItemDTO.self, from: audio).urls.first?.absoluteString,
                       "https://cdn.example/audio")
        XCTAssertEqual(try JSONDecoder().decode(DurlDTO.self, from: mp4).urls.first?.absoluteString,
                       "https://cdn.example/video.mp4")
    }

    @MainActor
    func testUnopenedSystemPlayerDoesNotReportPlayback() async throws {
        let session = PlayerSession(preferSystem: true)
        defer { session.shutdown() }
        let playing = try await session.waitForPlayback(timeout: .milliseconds(100))
        XCTAssertFalse(playing)
    }

    private func item(_ id: Int64, _ mode: DanmakuItem.Mode, _ ms: Int) -> DanmakuItem {
        DanmakuItem(id: id, timeMs: ms, text: "谁知道还有没有其他问题", color: 0xffffff, mode: mode, fontSize: 25)
    }

    func testScrollingDanmakuAvoidFixedAndOncomingText() throws {
        let layout = DanmakuLayoutEngine.build(items: [
            item(1, .scroll, 0), item(2, .top, 100), item(3, .bottom, 200),
            item(4, .reverse, 4000), item(5, .scroll, 17000)
        ], viewWidth: 750, viewHeight: 220, fontScale: 1)
        XCTAssertEqual(layout.fixed.count, 2)
        XCTAssertEqual(layout.moving.map(\.id), [1, 4, 5])
        XCTAssertEqual(layout.moving.map(\.row), [1, 2, 0])
    }

    @MainActor
    func testSolidDanmakuAndStopClearsVisibleText() async throws {
        let view = DanmakuView(frame: NSRect(x: 0, y: 0, width: 480, height: 240))
        view.clock = { 1 }
        view.load(items: [item(1, .top, 0)])
        view.start()
        defer { view.stop() }
        for _ in 0..<25 where view.layer?.sublayers?.isEmpty != false {
            try await Task.sleep(for: .milliseconds(20))
        }
        let layer = try XCTUnwrap(view.layer?.sublayers?.first as? CATextLayer)
        let text = try XCTUnwrap(layer.string as? NSAttributedString)
        XCTAssertNil(text.attribute(.strokeWidth, at: 0, effectiveRange: nil))
        XCTAssertGreaterThan(layer.shadowOpacity, 0)
        view.stop()
        XCTAssertNil(layer.superlayer)
    }
}
