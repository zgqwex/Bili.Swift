import Foundation
import ImageIO

/// One queue per grid. Only visible cells wait for presentation. A download that has
/// already started can finish and warm the cache even if its cell scrolls offscreen.
@MainActor
public final class VideoCoverQueue {
    private struct Request {
        let url: URL
        let index: Int
        let show: (CGImage?) -> Void
        var result: Result<CGImage, Error>?
    }

    private let images = NSCache<NSURL, CGImage>()
    private let download: @Sendable (URL) async throws -> CGImage
    private var waiting: [UUID: Request] = [:]
    private var active = Set<URL>()
    private var slow = Set<URL>()
    private var scheduled = false

    public convenience init() {
        self.init { url in
            guard url.scheme == "https" else { throw URLError(.unsupportedURL) }
            let (data, response) = try await Self.session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            return try Self.thumbnail(data)
        }
    }

    init(download: @escaping @Sendable (URL) async throws -> CGImage) {
        self.download = download
        images.totalCostLimit = 96 * 1024 * 1024
        images.countLimit = 192
    }

    public func cached(_ url: URL) -> CGImage? {
        images.object(forKey: url as NSURL)
    }

    @discardableResult
    public func request(_ url: URL, at index: Int, show: @escaping (CGImage?) -> Void) -> UUID {
        let id = UUID()
        waiting[id] = Request(url: url, index: index, show: show)
        schedule()
        return id
    }

    public func cancel(_ id: UUID) {
        if waiting.removeValue(forKey: id) != nil { schedule() }
    }

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        // Gather the grid's appearance callbacks before sorting. SwiftUI may mount cells in reverse order.
        Task { @MainActor [weak self] in
            self?.scheduled = false
            self?.process()
        }
    }

    private func process() {
        let ordered = waiting.sorted { $0.value.index < $1.value.index }
        var blocked = false
        for (id, request) in ordered {
            let result = request.result ?? cached(request.url).map { .success($0) }
            if let result {
                if !blocked, waiting.removeValue(forKey: id) != nil {
                    request.show(try? result.get())
                }
            } else {
                if !slow.contains(request.url) { blocked = true }
                if active.count < 6, active.insert(request.url).inserted {
                    start(request.url)
                }
            }
        }
    }

    private func start(_ url: URL) {
        Task { [weak self, download] in
            // A slow server must not hold up all following covers. Keep the original fetch alive.
            let deadline = Task { @MainActor [weak self] in
                try await Task.sleep(for: .milliseconds(900))
                self?.slow.insert(url)
                self?.schedule()
            }
            let result: Result<CGImage, Error>
            do { result = .success(try await download(url)) }
            catch { result = .failure(error) }
            deadline.cancel()
            guard let self else { return }
            active.remove(url)
            slow.remove(url)
            if case let .success(image) = result {
                images.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
            }
            for (id, request) in waiting where request.url == url {
                waiting[id]?.result = result
            }
            schedule()
        }
    }

    private nonisolated static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 0)
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config)
    }()

    nonisolated static func thumbnail(_ data: Data) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 640,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw URLError(.cannotDecodeContentData)
        }
        return image
    }
}
