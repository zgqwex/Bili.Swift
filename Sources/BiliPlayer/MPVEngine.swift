import Foundation
import Combine
import CLibmpv

public struct MPVOptions: Sendable {
    let live: Bool
    let hardwareDecoding: Bool
    let cacheMiB: Int
    let backCacheMiB: Int

    public init(hardwareDecoding: Bool = true, cacheMiB: Int = 256, backCacheMiB: Int = 64, live: Bool = false) {
        self.live = live
        self.hardwareDecoding = hardwareDecoding
        self.cacheMiB = [64, 128, 256, 512].contains(cacheMiB) ? cacheMiB : 256
        self.backCacheMiB = [16, 32, 64, 128].contains(backCacheMiB) ? backCacheMiB : 64
    }
}

/// libmpv 引擎封装：一个实例 = 一个 mpv handle。
/// 主队列处理非阻塞事件，独立渲染队列负责帧输出和销毁。
public final class MPVEngine: PlaybackEngine {
    private let api: BiliMPVFunctions

    // MARK: - 对外状态（主线程读取）

    @Published public private(set) var timePos: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var isPaused: Bool = true
    @Published public private(set) var volume: Double = 100
    @Published public private(set) var isFileLoaded: Bool = false
    @Published public private(set) var isFinished: Bool = false
    @Published public private(set) var isBuffering: Bool = true
    @Published public private(set) var mediaTitle: String = ""
    @Published public private(set) var lastError: String?

    /// 文件加载完成后回调（主线程），可再次加载音频轨等。
    public var onFileLoaded: (() -> Void)?
    /// 播放自然结束（eof）回调（主线程）。
    public var onEndOfFile: (() -> Void)?

    // MARK: - 私有

    private var handle: OpaquePointer?
    private var renderer: MPVRenderer?
    private var pendingAudio: [URL] = []
    private var commandID: UInt64 = 0
    private var audioCommand: UInt64?
    private var pendingStartSeconds: Double?
    private var isShutdown = false
    private enum Startup { case inactive, attachingTracks, preroll }
    private var startup: Startup = .inactive
    private var frameReady = false
    private var synchronizedTracks = false
    private var needsAudio = false
    private var audioReady = false
    private var cacheIdle = false
    private var cachedSeconds = 0.0
    private var cachePaused = false

    // MARK: - 初始化

    public static var isAvailable: Bool { MPVRuntime.loaded != nil }

    public init(view: MPVVideoView, options: MPVOptions = MPVOptions()) throws {
        guard let api = MPVRuntime.loaded else { throw BiliPlayerError.createFailed }
        self.api = api
        guard let h = api.create() else { throw BiliPlayerError.createFailed }
        handle = h

        // 通用选项（须在 mpv_initialize 前设置）
        setOptionString(h, "terminal", "no")
        setOptionString(h, "osd-bar", "no")
        setOptionString(h, "input-default-bindings", "no")
        setOptionString(h, "input-media-keys", "no")
        setOptionString(h, "idle", "yes")
        setOptionString(h, "keep-open", "yes")

        setOptionString(h, "vo", "libmpv")
        setOptionString(h, "hwdec", options.hardwareDecoding ? "videotoolbox-copy" : "no")
        // "sw-fast" is not a boolean option in the bundled runtime. Configure
        // the software renderer directly, keeping the full source dimensions.
        setOptionString(h, "sws-fast", "yes")
        setOptionString(h, "video-sync", "audio")

        // 音频
        setOptionString(h, "ao", "coreaudio")
        setOptionString(h, "audio-fallback-to-null", "yes")
        setOptionString(h, "volume-max", String(Int(PlaybackVolume.boostMax)))
        setOptionString(h, "volume", "100")

        // 网络缓存（B 站 CDN 分片流需要充足的预读）
        setOptionString(h, "cache", "yes")
        setOptionString(h, "cache-pause-initial", "yes")
        setOptionString(h, "cache-pause-wait", String(StartupBuffer.target))
        setOptionString(h, "network-timeout", "5")
        setOptionString(h, "demuxer-max-bytes", "\(options.cacheMiB)MiB")
        setOptionString(h, "demuxer-max-back-bytes", "\(options.backCacheMiB)MiB")

        // B 站 CDN 需要 Referer / UA
        setOptionString(h, "user-agent", BiliPlayerHTTP.userAgent)
        setOptionString(h, "http-header-fields", options.live
            ? "Referer: https://live.bilibili.com/" : "Referer: https://www.bilibili.com/")
        if options.live {
            setOptionString(h, "demuxer-readahead-secs", "4")
            setOptionString(h, "cache-secs", "4")
        }

        let rc = api.initialize(h)
        guard rc >= 0 else {
            api.terminate_destroy(h)
            handle = nil
            throw BiliPlayerError.initializeFailed(rc: rc)
        }

        // 日志走事件通道（调试时用环境变量 BILI_MPV_LOG=debug）
        let logLevel = ProcessInfo.processInfo.environment["BILI_MPV_LOG"] ?? "info"
        _ = api.request_log_messages(h, logLevel)

        do {
            renderer = try MPVRenderer(api: api, handle: h) { [weak self, weak view] image in
                view?.displayFrame(image)
                guard let self, self.startup != .inactive else { return }
                self.frameReady = view?.hasFrame == true
                self.startIfReady()
            }
        } catch {
            api.terminate_destroy(h)
            handle = nil
            throw error
        }

        // 事件泵
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        api.set_wakeup_callback(h, { d in
            guard let d else { return }
            let engine = Unmanaged<MPVEngine>.fromOpaque(d).takeUnretainedValue()
            engine.schedulePump()
        }, ctx)

        // 属性观察
        observe(h, "time-pos", MPV_FORMAT_DOUBLE, id: 1)
        observe(h, "duration", MPV_FORMAT_DOUBLE, id: 2)
        observe(h, "pause", MPV_FORMAT_FLAG, id: 3)
        observe(h, "volume", MPV_FORMAT_DOUBLE, id: 4)
        observe(h, "eof-reached", MPV_FORMAT_FLAG, id: 5)
        observe(h, "core-idle", MPV_FORMAT_FLAG, id: 6)
        observe(h, "media-title", MPV_FORMAT_STRING, id: 7)
        observe(h, "paused-for-cache", MPV_FORMAT_FLAG, id: 8)
        observe(h, "demuxer-cache-duration", MPV_FORMAT_DOUBLE, id: 9)
        observe(h, "audio-out-params/samplerate", MPV_FORMAT_INT64, id: 10)
        observe(h, "demuxer-cache-idle", MPV_FORMAT_FLAG, id: 11)
    }

    deinit {
        shutdown()
    }

    // MARK: - 加载与播放控制

    /// 加载视频（DASH 视频流）；audioURL 非空时在文件加载后挂为外部音轨。
    public func load(videoURL: URL, audioURL: URL?, startSeconds: Double? = nil) {
        load(videoURL: videoURL, audioURLs: audioURL.map { [$0] } ?? [], startSeconds: startSeconds)
    }

    func load(videoURL: URL, audioURLs: [URL], startSeconds: Double?) {
        guard let h = handle else { return }
        startup = .attachingTracks
        frameReady = false
        synchronizedTracks = false
        needsAudio = !audioURLs.isEmpty
        audioReady = false
        cachedSeconds = 0
        cacheIdle = false
        cachePaused = false
        audioCommand = nil
        pendingAudio = audioURLs
        pendingStartSeconds = startSeconds
        isFileLoaded = false
        isFinished = false
        isBuffering = true
        lastError = nil
        timePos = 0
        duration = 0
        // Keep the video clock stopped until the separate audio track is ready.
        pause()
        if command(h, ["loadfile", videoURL.absoluteString, "replace"]) < 0 {
            lastError = "无法启动视频加载"
        }
    }

    public func play() { setFlag("pause", false) }
    public func pause() { setFlag("pause", true) }
    public func togglePause() { setFlag("pause", !isPaused) }

    public func seek(to seconds: Double) {
        guard let h = handle else { return }
        command(h, ["seek", String(max(0, seconds)), "absolute+exact"])
    }

    public func seek(by delta: Double) {
        guard let h = handle else { return }
        command(h, ["seek", String(delta), "relative+exact"])
    }

    public func setVolume(_ value: Double) {
        guard let h = handle else { return }
        let clamped = min(PlaybackVolume.boostMax, max(0, value))
        _ = api.set_property_string(h, "volume", String(Int(clamped)))
        DispatchQueue.main.async { self.volume = clamped }
    }

    /// 播放倍速（0.25 ~ 3.0）
    public func setSpeed(_ value: Double) {
        guard let h = handle else { return }
        let clamped = min(3.0, max(0.25, value))
        _ = api.set_property_string(h, "speed", String(format: "%.2f", clamped))
    }

    /// 停止本次播放，保留引擎供下一分集使用。
    public func stop() {
        guard let h = handle else { return }
        startup = .inactive
        audioCommand = nil
        pendingAudio = []
        pendingStartSeconds = nil
        command(h, ["stop"])
        renderer?.resize(width: 0, height: 0)
        isFileLoaded = false
        lastError = nil
        timePos = 0
        duration = 0
    }

    /// 把当前渲染画面存成图片（走 vo 管线，不需要系统截屏权限）。调试用。
    @MainActor func statistics() -> String {
        guard let h = handle, !isShutdown else { return "mpv" }
        func integer(_ key: String) -> String {
            var value: Int64 = 0
            return api.get_property(h, key, MPV_FORMAT_INT64, &value) >= 0 ? String(value) : "—"
        }
        func decimal(_ key: String) -> String {
            var value = 0.0
            return api.get_property(h, key, MPV_FORMAT_DOUBLE, &value) >= 0 ? String(format: "%.2f", value) : "—"
        }
        return "mpv · \(integer("dwidth")) × \(integer("dheight")) · \(decimal("container-fps")) fps\n"
            + "缓存 \(decimal("demuxer-cache-duration")) s · 解码掉帧 \(integer("decoder-frame-drop-count")) · 输出掉帧 \(integer("frame-drop-count"))"
    }

    public func takeScreenshot(path: String) {
        guard let h = handle else { return }
        command(h, ["screenshot-to-file", path, "window"])
    }

    public func shutdown() {
        guard !isShutdown, let h = handle else { return }
        startup = .inactive
        isShutdown = true
        api.set_wakeup_callback(h, nil, nil)
        handle = nil
        let destroy = api.terminate_destroy!
        // The render context must be torn down before the mpv handle.
        renderer?.shutdown { destroy(h) }
        renderer = nil
    }

    // MARK: - 事件泵

    private func schedulePump() {
        DispatchQueue.main.async { [weak self] in
            self?.pumpEvents()
        }
    }

    private func pumpEvents() {
        guard let h = handle, !isShutdown else { return }
        while true {
            let event = api.wait_event(h, 0)
            guard let event else { break }
            switch event.pointee.event_id {
            case MPV_EVENT_NONE:
                startIfReady()
                return
            case MPV_EVENT_PROPERTY_CHANGE:
                handlePropertyChange(event.pointee.data)
            case MPV_EVENT_VIDEO_RECONFIG:
                var width: Int64 = 0, height: Int64 = 0
                if api.get_property(h, "dwidth", MPV_FORMAT_INT64, &width) >= 0,
                   api.get_property(h, "dheight", MPV_FORMAT_INT64, &height) >= 0 {
                    renderer?.resize(width: width, height: height)
                }
            case MPV_EVENT_SEEK:
                if startup != .inactive { synchronizedTracks = false }
            case MPV_EVENT_PLAYBACK_RESTART:
                // libmpv has aligned the active tracks after loading or seeking.
                if startup != .inactive { synchronizedTracks = true }
            case MPV_EVENT_FILE_LOADED:
                guard startup == .attachingTracks else { break }
                if pendingAudio.isEmpty { preparePlayback() } else { attachAudio() }
            case MPV_EVENT_COMMAND_REPLY:
                if event.pointee.reply_userdata == audioCommand {
                    audioCommand = nil
                    if event.pointee.error < 0 { attachAudio() } else { preparePlayback() }
                }
            case MPV_EVENT_END_FILE:
                endFile(event.pointee.data)
            case MPV_EVENT_LOG_MESSAGE:
                handleLog(event.pointee.data)
            case MPV_EVENT_SHUTDOWN:
                return
            default:
                break
            }
        }
    }

    private func handlePropertyChange(_ data: UnsafeMutableRawPointer?) {
        guard let data else { return }
        let prop = data.assumingMemoryBound(to: mpv_event_property.self).pointee
        guard let namePtr = prop.name else { return }
        let name = String(cString: namePtr)
        guard let valuePtr = prop.data else {
            if name == "audio-out-params/samplerate" { audioReady = false }
            if name == "demuxer-cache-duration" { cachedSeconds = 0 }
            return
        }

        switch (name, prop.format) {
        case ("time-pos", MPV_FORMAT_DOUBLE):
            let v = valuePtr.assumingMemoryBound(to: Double.self).pointee
            publish { self.timePos = v }
        case ("duration", MPV_FORMAT_DOUBLE):
            let v = valuePtr.assumingMemoryBound(to: Double.self).pointee
            if v.isFinite && v > 0 { publish { self.duration = v } }
        case ("pause", MPV_FORMAT_FLAG):
            let v = valuePtr.assumingMemoryBound(to: Int32.self).pointee
            publish { self.isPaused = v != 0 }
        case ("volume", MPV_FORMAT_DOUBLE):
            let v = valuePtr.assumingMemoryBound(to: Double.self).pointee
            publish { self.volume = v }
        case ("eof-reached", MPV_FORMAT_FLAG):
            let v = valuePtr.assumingMemoryBound(to: Int32.self).pointee
            publish { self.isFinished = v != 0 }
        case ("paused-for-cache", MPV_FORMAT_FLAG):
            let v = valuePtr.assumingMemoryBound(to: Int32.self).pointee
            cachePaused = v != 0
            if startup == .inactive { isBuffering = cachePaused }
        case ("audio-out-params/samplerate", MPV_FORMAT_INT64):
            audioReady = valuePtr.assumingMemoryBound(to: Int64.self).pointee > 0
        case ("demuxer-cache-idle", MPV_FORMAT_FLAG):
            cacheIdle = valuePtr.assumingMemoryBound(to: Int32.self).pointee != 0
        case ("demuxer-cache-duration", MPV_FORMAT_DOUBLE):
            cachedSeconds = valuePtr.assumingMemoryBound(to: Double.self).pointee
        case ("media-title", MPV_FORMAT_STRING):
            if let strPtr = valuePtr.assumingMemoryBound(to: UnsafePointer<CChar>?.self).pointee {
                // 事件里的字符串归 mpv 所有，仅在事件处理期间有效，不可 free。
                let s = String(cString: strPtr)
                publish { self.mediaTitle = s }
            }
        default:
            break
        }
    }

    private func attachAudio() {
        guard let h = handle else { return }
        while !pendingAudio.isEmpty {
            let url = pendingAudio.removeFirst()
            commandID &+= 1
            if command(h, ["audio-add", url.absoluteString, "select"], id: commandID) >= 0 {
                audioCommand = commandID
                return
            }
        }
        lastError = "音频线路连接失败"
    }

    private func preparePlayback() {
        guard startup == .attachingTracks else { return }
        startup = .preroll
        pendingAudio = []
        if let start = pendingStartSeconds, start > 0 {
            pendingStartSeconds = nil
            synchronizedTracks = false
            cachedSeconds = 0
            seek(to: start)
        }
    }

    /// Called on the main queue after draining mpv events and after frame delivery.
    /// Whichever signal arrives last starts playback exactly once.
    private func startIfReady() {
        guard startup == .preroll, let h = handle, lastError == nil,
              synchronizedTracks, frameReady, !needsAudio || audioReady, !cachePaused,
              StartupBuffer.ready(buffered: cachedSeconds, position: timePos,
                                  duration: duration, fullyCached: cacheIdle) else { return }
        startup = .inactive
        guard command(h, ["set", "pause", "no"]) >= 0 else {
            lastError = "无法开始播放"
            return
        }
        isBuffering = false
        isFileLoaded = true
        onFileLoaded?()
    }

    private func endFile(_ data: UnsafeMutableRawPointer?) {
        guard let data else { return }
        let end = data.assumingMemoryBound(to: mpv_event_end_file.self).pointee
        if end.reason == MPV_END_FILE_REASON_EOF {
            publish {
                self.isFinished = true
                self.onEndOfFile?()
            }
        } else if end.reason == MPV_END_FILE_REASON_ERROR {
            startup = .inactive
            audioCommand = nil
            isFileLoaded = false
            lastError = "视频流加载失败（mpv \(end.error)）"
        }
    }

    private func handleLog(_ data: UnsafeMutableRawPointer?) {
        guard let data else { return }
        let msg = data.assumingMemoryBound(to: mpv_event_log_message.self).pointee
        guard let textPtr = msg.text else { return }
        let levelName: String
        switch msg.log_level {
        case MPV_LOG_LEVEL_FATAL: levelName = "fatal"
        case MPV_LOG_LEVEL_ERROR: levelName = "error"
        case MPV_LOG_LEVEL_WARN: levelName = "warn"
        case MPV_LOG_LEVEL_INFO: levelName = "info"
        default: levelName = "v"
        }
        let prefix = msg.prefix.map { String(cString: $0) } ?? ""
        let text = String(cString: textPtr).trimmingCharacters(in: .whitespacesAndNewlines)
        let safeText = text.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        NSLog("[mpv/%@/%@] %@", levelName, prefix, String(safeText))

    }

    private func publish(_ body: @escaping () -> Void) {
        if Thread.isMainThread {
            body()
        } else {
            DispatchQueue.main.async(execute: body)
        }
    }

    // MARK: - C API 辅助

    private func observe(_ h: OpaquePointer, _ name: String, _ format: mpv_format, id: UInt64) {
        _ = name.withCString { api.observe_property(h, id, $0, format) }
    }

    private func setOptionString(_ h: OpaquePointer, _ key: String, _ value: String) {
        let result = key.withCString { k in
            value.withCString { v in
                api.set_option_string(h, k, v)
            }
        }
        if result < 0 {
            NSLog("[mpv] option %@ rejected (%d)", key, result)
        }
    }

    private func setFlag(_ key: String, _ on: Bool) {
        guard let h = handle else { return }
        _ = api.set_property_string(h, key, on ? "yes" : "no")
    }

    /// 以 NULL 结尾的字符串数组调用 mpv_command_async（避免 variadic C 接口）。
    @discardableResult
    private func command(_ h: OpaquePointer, _ args: [String], id: UInt64 = 0) -> Int32 {
        let cStrings: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = cStrings.map { UnsafePointer($0) }
        pointers.append(nil)
        return pointers.withUnsafeMutableBufferPointer { buf in
            api.command_async(h, id, buf.baseAddress)
        }
    }
}

// MARK: - 错误

public enum BiliPlayerError: Error, LocalizedError {
    case createFailed
    case initializeFailed(rc: Int32)

    public var errorDescription: String? {
        switch self {
        case .createFailed: return "无法创建 mpv 实例"
        case .initializeFailed(let rc): return "mpv 初始化失败（\(MPVRuntime.loaded?.error_string(rc).map { String(cString: $0) } ?? "?")）"
        }
    }
}

/// 播放器网络请求所需的公共标识（B 站 CDN 校验 Referer/UA）。
public enum BiliPlayerHTTP {
    public static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
}

/// The bundled mpv-core binaries require arm64 and macOS 27.2. Keep them out of
/// the app's load commands so the app and AVPlayer still work on older systems.
private enum MPVRuntime {
    static let loaded: BiliMPVFunctions? = {
        #if arch(arm64)
        guard #available(macOS 27.2, *),
              let framework = Bundle.main.privateFrameworksURL?.appendingPathComponent("mpv.framework") else { return nil }
        let executable = framework.appendingPathComponent("mpv").resolvingSymlinksInPath()
        var api = BiliMPVFunctions()
        guard bili_load_mpv(executable.path, &api) else { return nil }
        return api
        #else
        return nil
        #endif
    }()
}
