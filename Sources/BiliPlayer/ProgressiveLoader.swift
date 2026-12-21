import AVFoundation
import UniformTypeIdentifiers

/// AVPlayer's progressive requests need the same Referer as the mpv backend.
/// A loader is bound to one URL returned by the play API. No local HTTP server,
/// private AVFoundation options, persistent cache or account cookies are needed.
final class ProgressiveLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate, @unchecked Sendable {
    private let url: URL
    private var session: URLSession!
    // Both delegates are serialized on the main queue.
    private var pending = [Int: AVAssetResourceLoadingRequest]()

    init(url: URL) {
        self.url = url
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 18
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }

    func makeAsset() -> AVURLAsset {
        let asset = AVURLAsset(url: URL(string: "biliswift-stream://video/media.mp4")!)
        asset.resourceLoader.setDelegate(self, queue: .main)
        return asset
    }

    func invalidate() {
        pending.removeAll()
        session.invalidateAndCancel()
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loading: AVAssetResourceLoadingRequest) -> Bool {
        var request = URLRequest(url: url)
        request.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        request.setValue(BiliPlayerHTTP.userAgent, forHTTPHeaderField: "User-Agent")
        let data = loading.dataRequest
        let start = data?.requestedOffset ?? 0
        let length = Int64(max(1, data?.requestedLength ?? 2))
        let end = data?.requestsAllDataToEndOfResource == true ? "" : String(start + (length - 1))
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        let task = session.dataTask(with: request)
        pending[task.taskIdentifier] = loading
        task.resume()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loading: AVAssetResourceLoadingRequest) {
        guard let id = pending.first(where: { $0.value === loading })?.key else { return }
        pending[id] = nil
        session.getAllTasks { tasks in tasks.first { $0.taskIdentifier == id }?.cancel() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let id = dataTask.taskIdentifier
        guard let loading = pending[id], let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            return
        }
        let start = loading.dataRequest?.requestedOffset ?? 0
        let range = http.value(forHTTPHeaderField: "Content-Range")
        guard (http.statusCode == 206 && range?.hasPrefix("bytes \(start)-") == true)
                || (http.statusCode == 200 && start == 0) else {
            pending[id] = nil
            loading.finishLoading(with: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }
        if let info = loading.contentInformationRequest {
            info.contentType = UTType.mpeg4Movie.identifier
            info.contentLength = range?.split(separator: "/").last.flatMap { Int64($0) } ?? response.expectedContentLength
            info.isByteRangeAccessSupported = http.statusCode == 206
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let loading = pending[dataTask.taskIdentifier], let request = loading.dataRequest else { return }
        let remaining = Int64(request.requestedLength) - (request.currentOffset - request.requestedOffset)
        if !request.requestsAllDataToEndOfResource && Int64(data.count) >= remaining {
            request.respond(with: data.prefix(Int(max(0, remaining))))
            pending[dataTask.taskIdentifier] = nil
            loading.finishLoading()
            dataTask.cancel()
        } else {
            request.respond(with: data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let loading = pending.removeValue(forKey: task.taskIdentifier) else { return }
        if let error { loading.finishLoading(with: error) }
        else { loading.finishLoading() }
    }
}
