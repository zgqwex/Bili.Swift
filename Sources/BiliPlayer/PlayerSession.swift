import AppKit
import AVFoundation
import Combine

public enum PlaybackVolume {
    public static let normalMax = 100.0
    public static let boostMax = 150.0

    public static func stepped(from value: Double, increasing: Bool, systemPlayer: Bool) -> Double {
        let maximum = systemPlayer ? normalMax : boostMax
        let current = min(maximum, max(0, value.rounded()))
        // Always stop at unity gain, including when the last slider value was 98%.
        if increasing { return min(current < normalMax ? normalMax : maximum, current + 5) }
        return max(current > normalMax ? normalMax : 0, current - 5)
    }
}

public protocol PlaybackEngine: ObservableObject {
    var timePos: Double { get }
    var duration: Double { get }
    var isPaused: Bool { get }
    var volume: Double { get }
    var isFileLoaded: Bool { get }
    var isFinished: Bool { get }
    var isBuffering: Bool { get }
    var lastError: String? { get }
    func load(videoURL: URL, audioURL: URL?, startSeconds: Double?)
    func play()
    func pause()
    func togglePause()
    func seek(to seconds: Double)
    func seek(by delta: Double)
    func setVolume(_ value: Double)
    func setSpeed(_ value: Double)
    func stop()
    func shutdown()
}

/// Both surfaces use the same controls, timeline, danmaku clock and local history.
@MainActor
public final class PlayerSession {
    public let videoView: NSView
    public let engine: any PlaybackEngine
    public var usesSystemPlayer: Bool { engine is SystemEngine }

    private var lastTimePos: Double = 0
    private var lastWallTime: Double = 0
    private var closed = false

    public init(preferSystem: Bool = false, mpvOptions: MPVOptions = MPVOptions()) {
        if !preferSystem {
            let view = MPVVideoView()
            if let mpv = try? MPVEngine(view: view, options: mpvOptions) {
                engine = mpv
                videoView = view
                return
            }
        }
        let system = SystemEngine()
        engine = system
        let view = NSView()
        view.wantsLayer = true
        view.layer = AVPlayerLayer(player: system.player)
        videoView = view
    }

    /// Reuse the decoded frames and audio clock. A mirror never opens a second stream.
    public func makeMirror() -> NSView {
        if let primary = videoView as? MPVVideoView {
            let mirror = MPVVideoView()
            mirror.displayFrame(primary.currentFrame)
            primary.mirror = mirror
            return mirror
        }
        let view = NSView()
        view.wantsLayer = true
        view.layer = AVPlayerLayer(player: (engine as? SystemEngine)?.player)
        return view
    }

    public func statistics() -> String {
        if let mpv = engine as? MPVEngine { return mpv.statistics() }
        guard let item = (engine as? SystemEngine)?.player.currentItem else { return "AVPlayer" }
        let size = item.presentationSize
        let drops = item.accessLog()?.events.last?.numberOfDroppedVideoFrames
        return "AVPlayer · \(Int(size.width)) × \(Int(size.height))" + (drops.map { " · 掉帧 \($0)" } ?? "")
    }

    public func play(videoURL: URL, audioURL: URL?, audioBackups: [URL] = [], startSeconds: Double? = nil) {
        lastTimePos = 0
        lastWallTime = 0
        if let mpv = engine as? MPVEngine {
            (videoView as? MPVVideoView)?.displayFrame(nil)
            mpv.load(videoURL: videoURL, audioURLs: (audioURL.map { [$0] } ?? []) + audioBackups, startSeconds: startSeconds)
        } else {
            engine.load(videoURL: videoURL, audioURL: audioURL, startSeconds: startSeconds)
        }
    }

    /// A loaded manifest or an initial seek alone does not mean frames are advancing.
    public func waitForPlayback(timeout: Duration = .seconds(8)) async throws -> Bool {
        let deadline = ContinuousClock.now + timeout
        var firstTime: Double?
        while !closed, engine.lastError == nil, ContinuousClock.now < deadline {
            let visible = (videoView as? MPVVideoView)?.hasFrame ?? (videoView.layer as? AVPlayerLayer)?.isReadyForDisplay ?? false
            if engine.isFileLoaded, !engine.isBuffering, visible {
                if engine.isFinished { return true }
                // A single decoded frame can be displayed while the audio clock
                // is still starting. Keep the loading overlay until it advances.
                if let firstTime, engine.timePos - firstTime >= 0.06 { return true }
                if firstTime == nil { firstTime = engine.timePos }
            } else {
                firstTime = nil
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        return false
    }

    public func currentSeconds(rate: Double = 1) -> Double {
        let t = engine.timePos
        if t != lastTimePos {
            lastTimePos = t
            lastWallTime = CACurrentMediaTime()
            return t
        }
        guard !engine.isPaused, !engine.isFinished, !engine.isBuffering else { return lastTimePos }
        let elapsed = CACurrentMediaTime() - lastWallTime
        return lastTimePos + (elapsed > 0 && elapsed < 0.3 ? elapsed * rate : 0)
    }

    /// Capture just the decoded video, without transport controls or danmaku.
    public func currentFrame() -> CGImage? {
        guard !closed, engine.isFileLoaded else { return nil }
        if let view = videoView as? MPVVideoView { return view.currentFrame }
        return (engine as? SystemEngine)?.currentFrame()
    }

    public func shutdown() {
        closed = true
        engine.shutdown()
    }
}
