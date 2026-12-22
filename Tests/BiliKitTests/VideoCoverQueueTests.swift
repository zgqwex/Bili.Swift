import CoreGraphics
import Foundation
import XCTest
@testable import BiliKit

final class VideoCoverQueueTests: XCTestCase {
    private let first = URL(string: "https://example.invalid/1")!
    private let second = URL(string: "https://example.invalid/2")!

    /// Complete requests explicitly, independently of the order in which the cells appeared.
    @MainActor
    private final class Downloads {
        var calls: [URL] = []
        var pending: [URL: CheckedContinuation<CGImage, Error>] = [:]

        func fetch(_ url: URL) async throws -> CGImage {
            calls.append(url)
            return try await withCheckedThrowingContinuation { pending[url] = $0 }
        }

        func finish(_ url: URL) {
            let context = CGContext(data: nil, width: 16, height: 9, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            pending.removeValue(forKey: url)?.resume(returning: context.makeImage()!)
        }
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            if ContinuousClock.now >= deadline { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @MainActor
    func testReverseArrivalAndSharedURLKeepGridOrderAndReuseDecodedImage() async throws {
        let downloads = Downloads()
        let queue = VideoCoverQueue { try await downloads.fetch($0) }
        var shown: [Int] = []
        queue.request(second, at: 2) { _ in shown.append(2) }
        queue.request(second, at: 1) { _ in shown.append(1) }
        queue.request(first, at: 0) { _ in shown.append(0) }
        try await waitUntil { downloads.pending.count == 2 }
        downloads.finish(second)
        try await waitUntil { queue.cached(second) != nil }
        XCTAssertTrue(shown.isEmpty)
        downloads.finish(first)
        try await waitUntil { shown.count == 3 }
        XCTAssertEqual(shown, [0, 1, 2])

        let original = try XCTUnwrap(queue.cached(first))
        queue.request(first, at: 0) { image in
            XCTAssertTrue(image === original)
            shown.append(0)
        }
        try await waitUntil { shown.count == 4 }
        XCTAssertEqual(downloads.calls.count, 2)
    }

    @MainActor
    func testScrollingAwayReleasesNextCoverAndReturningJoinsExistingDownload() async throws {
        let downloads = Downloads()
        let queue = VideoCoverQueue { try await downloads.fetch($0) }
        var shown: [Int] = []
        let old = queue.request(first, at: 0) { _ in XCTFail("Recycled cell received an image") }
        queue.request(second, at: 1) { _ in shown.append(1) }
        try await waitUntil { downloads.pending.count == 2 }
        downloads.finish(second)
        try await waitUntil { queue.cached(second) != nil }
        queue.cancel(old)
        try await waitUntil { shown == [1] }
        queue.request(first, at: 0) { _ in shown.append(0) }
        downloads.finish(first)
        try await waitUntil { shown == [1, 0] }
        XCTAssertEqual(downloads.calls.count, 2)
    }

    @MainActor
    func testFailureDoesNotBlockNextCoverOrPoisonCache() async throws {
        let downloads = Downloads()
        let queue = VideoCoverQueue { try await downloads.fetch($0) }
        var shown: [Bool] = []
        queue.request(first, at: 0) { shown.append($0 != nil) }
        queue.request(second, at: 1) { shown.append($0 != nil) }
        try await waitUntil { downloads.pending.count == 2 }
        downloads.finish(second)
        downloads.pending.removeValue(forKey: first)?.resume(throwing: URLError(.badServerResponse))
        try await waitUntil { shown.count == 2 }
        XCTAssertEqual(shown, [false, true])
        XCTAssertNil(queue.cached(first))
        queue.request(first, at: 0) { shown.append($0 != nil) }
        try await waitUntil { downloads.pending[first] != nil }
        downloads.finish(first)
        try await waitUntil { shown.count == 3 }
        XCTAssertEqual(shown.last, true)
    }

    @MainActor
    func testStalledCoverCanFinishLateWithoutBlockingGrid() async throws {
        let downloads = Downloads()
        let queue = VideoCoverQueue { try await downloads.fetch($0) }
        var shown: [Int] = []
        queue.request(first, at: 0) { _ in shown.append(0) }
        queue.request(second, at: 1) { _ in shown.append(1) }
        try await waitUntil { downloads.pending.count == 2 }
        downloads.finish(second)
        try await waitUntil { shown == [1] }
        downloads.finish(first)
        try await waitUntil { shown == [1, 0] }
    }
}
