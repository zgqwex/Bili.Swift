import AVFoundation
import Combine
import CoreImage

/// Native progressive MP4 playback on systems without a compatible mpv runtime.
final class SystemEngine: PlaybackEngine {
    let player = AVPlayer()
    @Published private(set) var timePos = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var isPaused = true
    @Published private(set) var volume = 100.0
    @Published private(set) var isFileLoaded = false
    @Published private(set) var isFinished = false
    @Published private(set) var isBuffering = true
    @Published private(set) var lastError: String?

    private var startup: Task<Void, Never>?
    private var loader: ProgressiveLoader?
    private var speed: Float = 1
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var bufferObserver: NSKeyValueObservation?
    private var finishObserver: NSObjectProtocol?
    private var videoOutput: AVPlayerItemVideoOutput?

    func load(videoURL: URL, audioURL: URL?, startSeconds: Double?) {
        stop()
        isFinished = false
        lastError = nil
        isBuffering = true
        let hls = videoURL.pathExtension.lowercased() == "m3u8"
        let asset: AVURLAsset
        if hls {
            // HLS playlists and segments are scheduled by AVFoundation, never the MP4 range loader.
            asset = AVURLAsset(url: videoURL, options: [AVURLAssetHTTPUserAgentKey: BiliPlayerHTTP.userAgent])
        } else {
            let loader = ProgressiveLoader(url: videoURL)
            self.loader = loader
            asset = loader.makeAsset()
        }
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 3
        player.automaticallyWaitsToMinimizeStalling = true
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        videoOutput = output
        player.replaceCurrentItem(with: item)
        statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, self.player.currentItem === item else { return }
                switch item.status {
                case .failed:
                    self.lastError = item.error?.localizedDescription ?? "系统播放器加载失败"
                    self.isBuffering = false
                case .readyToPlay:
                    self.duration = item.duration.seconds.isFinite ? item.duration.seconds : 0
                    if hls {
                        self.isFileLoaded = true
                        self.play()
                    } else {
                        self.prepare(item, startSeconds: startSeconds)
                    }
                default: break
                }
            }
        }
        bufferObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self, self.player.currentItem === item else { return }
                guard self.isFileLoaded else { return }
                self.isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
            guard let self, self.player.currentItem === item, t.seconds.isFinite else { return }
            self.timePos = max(0, t.seconds)
        }
        finishObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: item, queue: .main) { [weak self] _ in
                self?.isPaused = true
                self?.isFinished = true
            }
    }

    private func prepare(_ item: AVPlayerItem, startSeconds: Double?) {
        guard startup == nil, !isFileLoaded else { return }
        let player = self.player
        let rate = speed
        startup = Task { @MainActor [weak self] in
            if let startSeconds, startSeconds > 0 {
                let time = CMTime(seconds: startSeconds, preferredTimescale: 600)
                guard await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) else { return }
            }
            guard !Task.isCancelled, player.currentItem === item, player.status == .readyToPlay,
                  await player.preroll(atRate: rate) else { return }
            while !Task.isCancelled, player.currentItem === item, item.status == .readyToPlay {
                let time = item.currentTime()
                // Only count bytes contiguous with the playback position after a seek.
                let range = item.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(time) }
                let buffered = (range?.end.seconds ?? time.seconds) - time.seconds
                if StartupBuffer.ready(buffered: buffered, position: time.seconds, duration: item.duration.seconds,
                                       fullyCached: item.isPlaybackBufferFull) {
                    self?.startup = nil
                    self?.isFileLoaded = true
                    self?.isBuffering = false
                    self?.play()
                    return
                }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    func currentFrame() -> CGImage? {
        guard let buffer = videoOutput?.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: nil)
        else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(image, from: image.extent)
    }

    func play() {
        if isFinished { seek(to: 0) }
        player.rate = speed
        isPaused = false
    }

    func pause() { player.pause(); isPaused = true }
    func togglePause() { isPaused ? play() : pause() }
    func seek(to seconds: Double) {
        isFinished = false
        player.seek(to: CMTime(seconds: max(0, min(seconds, duration)), preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seek(by delta: Double) { seek(to: timePos + delta) }
    func setVolume(_ value: Double) {
        volume = min(PlaybackVolume.normalMax, max(0, value))
        player.volume = Float(volume / 100)
    }
    func setSpeed(_ value: Double) {
        speed = Float(value)
        if !isPaused { player.rate = speed }
    }
    func stop() {
        startup?.cancel()
        startup = nil
        player.cancelPendingPrerolls()
        player.currentItem?.cancelPendingSeeks()
        pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let finishObserver { NotificationCenter.default.removeObserver(finishObserver) }
        timeObserver = nil
        finishObserver = nil
        bufferObserver = nil
        statusObserver = nil
        player.replaceCurrentItem(with: nil)
        videoOutput = nil
        loader?.invalidate()
        loader = nil
        timePos = 0
        duration = 0
        isFileLoaded = false
        lastError = nil
    }
    func shutdown() { stop() }
    deinit { stop() }
}
