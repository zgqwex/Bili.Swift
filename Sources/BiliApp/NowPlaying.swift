import AppKit
import BiliKit
import BiliPlayer
import Combine
import MediaPlayer

/// One owner for the system transport controls, including when the window is minimized.
@MainActor
final class NowPlaying: ObservableObject {
    struct State: Equatable {
        let paused: Bool
        let buffering: Bool
        let finished: Bool
        let speed: Double
        let duration: Double

        var rate: Double { paused || buffering || finished ? 0 : speed }
    }

    enum Action: Sendable {
        case play, pause, toggle, position(Double), skip(Double), part(Int), speed(Double)
        case volume(up: Bool), mute, danmaku
    }

    let revealControls = PassthroughSubject<Void, Never>()
    @Published private(set) var state: State? {
        didSet { keepAwake((state?.rate ?? 0) > 0) }
    }
    private var playbackActivity: NSObjectProtocol?
    private(set) weak var model: DetailModel?
    private(set) weak var live: LivePlayback?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var observer: AnyCancellable?
    private var coverTask: Task<Void, Never>?
    private var metadata: [String: Any] = [:]
    private var lastTime = 0.0
    private var lastUpdate = 0.0
    private var generation = UUID()

    // Media metadata alone doesn't keep a Mac awake. Use the same playback
    // transitions for video and live streams, independent of the visible window.
    private func keepAwake(_ playing: Bool) {
        if playing, playbackActivity == nil {
            playbackActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
                reason: "Bili.Swift video playback"
            )
        } else if !playing, let playbackActivity {
            ProcessInfo.processInfo.endActivity(playbackActivity)
            self.playbackActivity = nil
        }
    }

    deinit {
        if let playbackActivity { ProcessInfo.processInfo.endActivity(playbackActivity) }
    }

    func attach(_ owner: DetailModel) {
        if model !== owner { clear() }
        live = nil
        model = owner
    }

    func startLive(_ owner: LivePlayback) {
        guard let player = owner.player else { return }
        clear()
        model = nil
        live = owner
        metadata = [
            MPMediaItemPropertyTitle: owner.title,
            MPMediaItemPropertyArtist: owner.host?.name ?? "哔哩直播",
            MPNowPlayingInfoPropertyExternalContentIdentifier: "live-\(owner.roomID)",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: true
        ]
        registerCommands()
        observe(player.engine)
        update(force: true)
    }

    func detachLive(_ owner: LivePlayback) {
        guard live === owner else { return }
        clear()
        live = nil
    }

    func reset(_ owner: DetailModel) {
        if model === owner { clear() }
    }

    func detach(_ owner: DetailModel) {
        guard model === owner else { return }
        clear()
        model = nil
    }

    private func clear() {
        generation = UUID()
        observer = nil
        coverTask?.cancel()
        coverTask = nil
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets.removeAll()
        guard !metadata.isEmpty else { return }
        state = nil
        metadata.removeAll()
        let center = MPNowPlayingInfoCenter.default()
        center.playbackState = .stopped
        center.nowPlayingInfo = nil
    }

    func start(_ owner: DetailModel, page: VideoPage) {
        guard model === owner, let detail = owner.detail else { return }
        clear()
        let multiple = detail.pages.count > 1
        let title = multiple ? "P\(page.index) · \(page.title)" : detail.title
        metadata = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: detail.authorName,
            MPNowPlayingInfoPropertyExternalContentIdentifier: "\(detail.bvid)-\(page.id)",
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: false
        ]
        if multiple, let index = detail.pages.firstIndex(where: { $0.id == page.id }) {
            metadata[MPMediaItemPropertyAlbumTitle] = detail.title
            metadata[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index
            metadata[MPNowPlayingInfoPropertyPlaybackQueueCount] = detail.pages.count
        }
        if owner.privatePlay { metadata = [MPMediaItemPropertyTitle: "无痕播放"] }
        registerCommands()
        observe(owner.player.engine)
        update(force: true)
        if !owner.privatePlay, let url = detail.coverURL, url.scheme == "https" {
            coverTask = Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      !Task.isCancelled, let image = NSImage(data: data), let self else { return }
                metadata[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                update(force: true)
            }
        }
    }

    private func observe<E: PlaybackEngine>(_ engine: E) {
        observer = engine.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
    }

    // macOS advances elapsed time at the published rate. Republish on changes,
    // jumps and periodic corrections, not for every frame delivered by mpv.
    func update(force: Bool = false) {
        guard !metadata.isEmpty else { return }
        guard let engine = live?.player?.engine ?? model?.player.engine,
              engine.lastError == nil, engine.isFileLoaded else { clear(); return }
        let duration = engine.duration.isFinite ? max(0, engine.duration) : 0
        let current = State(paused: engine.isPaused, buffering: engine.isBuffering,
                            finished: engine.isFinished, speed: model?.speed ?? 1, duration: live == nil ? duration : 0)
        let position = engine.timePos.isFinite ? max(0, engine.timePos) : 0
        let now = ProcessInfo.processInfo.systemUptime
        let predicted = lastTime + (now - lastUpdate) * current.rate
        let tolerance = current.rate == 0 ? 0.01 : 0.6
        guard force || state != current || abs(predicted - position) > tolerance ||
                (current.rate > 0 && now - lastUpdate > 15) else { return }
        if state != current { state = current }
        lastTime = position
        lastUpdate = now
        if live == nil {
            metadata[MPMediaItemPropertyPlaybackDuration] = duration
            metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        } else {
            metadata[MPMediaItemPropertyTitle] = live?.title
            metadata[MPMediaItemPropertyArtist] = live?.host?.name ?? "哔哩直播"
        }
        metadata[MPNowPlayingInfoPropertyPlaybackRate] = current.rate
        metadata[MPNowPlayingInfoPropertyDefaultPlaybackRate] = current.speed
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = metadata
        center.playbackState = current.finished ? .stopped : current.paused ? .paused :
            current.buffering ? .interrupted : .playing
    }

    func perform(_ action: Action) {
        guard state != nil else { return }
        revealControls.send()
        if let live, let engine = live.player?.engine {
            switch action {
            case .play: engine.play()
            case .pause: engine.pause()
            case .toggle: engine.togglePause()
            case .volume(let up): live.stepVolume(up: up)
            case .mute: live.toggleMute()
            case .danmaku: live.showDanmaku.toggle()
            default: break
            }
            return
        }
        guard let model, !model.loadingStream else { return }
        let engine = model.player.engine
        func seek(to seconds: Double) {
            guard seconds.isFinite, engine.duration > 0 else { return }
            engine.seek(to: min(engine.duration, max(0, seconds)))
        }
        switch action {
        case .play,
             .toggle where engine.isFinished:
            if engine.isFinished { engine.seek(to: 0) }
            engine.play()
        case .pause: engine.pause()
        case .toggle: engine.togglePause()
        case .position(let seconds): seek(to: seconds)
        case .skip(let seconds): seek(to: engine.timePos + seconds)
        case .speed(let rate):
            guard Preferences.rates.contains(rate) else { return }
            model.setRate(rate)
        case .part(let step): model.navigatePage(offset: step)
        case .volume(let up): model.stepVolume(up: up)
        case .mute: model.toggleMute()
        case .danmaku: model.toggleDanmaku()
        }
    }

    private func registerCommands() {
        let remote = MPRemoteCommandCenter.shared()
        bind(remote.playCommand) { _ in .play }
        bind(remote.pauseCommand) { _ in .pause }
        bind(remote.togglePlayPauseCommand) { _ in .toggle }
        if live != nil {
            for command in [remote.changePlaybackPositionCommand, remote.nextTrackCommand,
                            remote.previousTrackCommand, remote.skipForwardCommand,
                            remote.skipBackwardCommand, remote.changePlaybackRateCommand] as [MPRemoteCommand] {
                command.isEnabled = false
            }
            return
        }
        bind(remote.changePlaybackPositionCommand) {
            ($0 as? MPChangePlaybackPositionCommandEvent).map { .position($0.positionTime) }
        }
        bind(remote.nextTrackCommand, enabled: model?.canNavigate(1) == true) { _ in .part(1) }
        bind(remote.previousTrackCommand, enabled: model?.canNavigate(-1) == true) { _ in .part(-1) }
        remote.skipForwardCommand.preferredIntervals = [NSNumber(value: UserDefaults.standard.integer(forKey: Preferences.forward))]
        remote.skipBackwardCommand.preferredIntervals = [NSNumber(value: UserDefaults.standard.integer(forKey: Preferences.backward))]
        bind(remote.skipForwardCommand) { ($0 as? MPSkipIntervalCommandEvent).map { .skip($0.interval) } }
        bind(remote.skipBackwardCommand) { ($0 as? MPSkipIntervalCommandEvent).map { .skip(-$0.interval) } }
        remote.changePlaybackRateCommand.supportedPlaybackRates = Preferences.rates.map { NSNumber(value: $0) }
        bind(remote.changePlaybackRateCommand) {
            ($0 as? MPChangePlaybackRateCommandEvent).map { .speed(Double($0.playbackRate)) }
        }
    }

    private func bind(_ command: MPRemoteCommand, enabled: Bool = true,
                      action: @escaping @Sendable (MPRemoteCommandEvent) -> Action?) {
        command.isEnabled = enabled
        guard enabled else { return }
        let token = generation
        let target = command.addTarget { [weak self] event in
            guard let request = action(event) else { return .commandFailed }
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.perform(request)
            }
            return .success
        }
        targets.append((command, target))
    }
}
