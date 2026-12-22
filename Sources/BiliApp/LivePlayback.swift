import BiliKit
import BiliPlayer
import SwiftUI

@MainActor
final class LivePlayback: ObservableObject {
    let roomID: Int64
    let chat = LiveChat()
    @Published var showDanmaku = UserDefaults.standard.bool(forKey: Preferences.danmaku)
    @Published var showChat = !UserDefaults.standard.bool(forKey: "BiliSwift.hideLiveChat") {
        didSet { UserDefaults.standard.set(!showChat, forKey: "BiliSwift.hideLiveChat") }
    }
    @Published private(set) var room: LiveRoom?
    @Published private(set) var host: MomentAuthor?
    @Published private(set) var player: PlayerSession?
    @Published private(set) var stream: LiveStream?
    @Published private(set) var request = UUID()
    @Published private(set) var loading = "正在进入直播间…"
    @Published private(set) var problem: String?
    @Published private(set) var quality = 0
    @Published private(set) var note: String?
    @Published private(set) var muted = CommandLine.arguments.contains("--mute")
    @Published private(set) var volume = UserDefaults.standard.double(forKey: Preferences.volume)
    @Published private(set) var volumeHint = false
    private var hintTask: Task<Void, Never>?
    private var requested = 10000
    private var chosen = false
    private var pauseAfterChange = false
    private weak var controls: NowPlaying?

    init(_ roomID: Int64) { self.roomID = roomID }

    var title: String {
        if let title = room?.title, !title.isEmpty { return title }
        return "直播间 \(roomID)"
    }
    var actualVolume: Double { muted ? 0 : min(player?.usesSystemPlayer == true ? 100 : 150, volume) }

    func loadInfo() async {
        guard let info = try? await BiliClient.shared.liveInfo(roomID), !Task.isCancelled else { return }
        room = info
        if info.uid > 0, host?.id != info.uid,
           let author = try? await BiliClient.shared.liveHost(uid: info.uid), !Task.isCancelled {
            host = author
        }
        if controls?.live === self { controls?.update(force: true) }
    }

    func restart(quality: Int? = nil) {
        pauseAfterChange = quality != nil && player?.engine.isPaused == true
        if let quality { requested = quality; chosen = true }
        request = UUID()
    }

    // Bound both initial failover and reconnects. Every reconnect asks for fresh signed URLs.
    func run(_ nowPlaying: NowPlaying) async {
        controls = nowPlaying
        let token = request
        guard !Task.isCancelled else { return }
        problem = nil
        note = nil
        closePlayer()
        for attempt in 0...1 {
            loading = attempt == 0 ? "正在获取直播信号…" : "信号中断，正在重连…"
            do {
                let data = try await BiliClient.shared.liveStream(roomID, quality: requested)
                guard !Task.isCancelled, token == request else { return }
                stream = data
                if let reason = data.restriction { problem = reason; return }
                let system = UserDefaults.standard.bool(forKey: "BiliSwift.useSystemPlayer") || !MPVEngine.isAvailable
                let lines = data.candidates(system: system, requested: requested)
                guard !lines.isEmpty else {
                    problem = system ? "该房间没有系统播放器可用的 HLS 线路" : "暂无可播放的直播线路"
                    return
                }
                var connected = false
                for (index, line) in lines.prefix(3).enumerated() {
                    guard !Task.isCancelled, token == request else { return }
                    loading = index == 0 ? "正在缓冲直播…" : "正在切换备用线路…"
                    let session = PlayerSession(preferSystem: system, mpvOptions: Preferences.mpvOptions(live: true))
                    player = session
                    session.engine.setVolume(pauseAfterChange ? 0 : actualVolume)
                    session.play(videoURL: line.url, audioURL: nil)
                    let started = try await session.waitForPlayback(timeout: .seconds(10))
                    guard !Task.isCancelled, token == request else { return }
                    if started && !session.engine.isFinished {
                        if pauseAfterChange {
                            session.engine.pause()
                            session.engine.setVolume(actualVolume)
                            pauseAfterChange = false
                        }
                        quality = line.quality
                        note = chosen && requested != quality ? "B 站当前提供\(data.label(quality))" : nil
                        loading = ""
                        connected = true
                        nowPlaying.startLive(self)
                        var stalled = 0
                        var lastTime = session.engine.timePos
                        while !session.engine.isFinished && session.engine.lastError == nil {
                            try await Task.sleep(for: .seconds(1))
                            guard !Task.isCancelled, token == request else { return }
                            let engine = session.engine
                            stalled = !engine.isPaused && engine.timePos == lastTime ? stalled + 1 : 0
                            if stalled >= 12 { break }
                            lastTime = engine.timePos
                        }
                        closePlayer()
                        break
                    }
                    closePlayer()
                }
                guard connected else { problem = "直播线路连接失败，请重试或前往 B 站观看"; return }
            } catch {
                guard !Task.isCancelled, token == request else { return }
                closePlayer()
                problem = error.localizedDescription
                return
            }
        }
        problem = "直播已结束或信号中断"
    }

    func toggleMute() {
        muted.toggle()
        player?.engine.setVolume(actualVolume)
    }

    func applyVolume(_ value: Double) {
        guard value.isFinite else { return }
        volume = min(150, max(0, value))
        muted = false
        player?.engine.setVolume(actualVolume)
    }

    func changeVolume(_ value: Double) {
        applyVolume(value.rounded())
        UserDefaults.standard.set(volume, forKey: Preferences.volume)
    }

    func stepVolume(up: Bool) {
        guard let player, player.videoView.window?.attachedSheet == nil else { return }
        changeVolume(PlaybackVolume.stepped(from: volume, increasing: up, systemPlayer: player.usesSystemPlayer))
        hintTask?.cancel()
        volumeHint = true
        hintTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { self?.volumeHint = false }
        }
    }

    private func closePlayer() {
        chat.resetOverlay()
        controls?.detachLive(self)
        player?.shutdown()
        player = nil
    }

    func teardown() {
        hintTask?.cancel()
        closePlayer()
    }
}
