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
    }

    @Published private(set) var state: State?
    private(set) weak var model: DetailModel?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var observer: AnyCancellable?
    private var coverTask: Task<Void, Never>?
    private var metadata: [String: Any] = [:]
    private var lastTime = 0.0
    private var lastUpdate = 0.0
    private var generation = UUID()

    func attach(_ owner: DetailModel) {
        if model !== owner { clear() }
        model = owner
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
        registerCommands()
        observe(owner.player.engine)
        update(force: true)
        if let url = detail.coverURL, url.scheme == "https" {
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
        guard let model, !metadata.isEmpty else { return }
        let engine = model.player.engine
        guard engine.lastError == nil, engine.isFileLoaded else { clear(); return }
        let duration = engine.duration.isFinite ? max(0, engine.duration) : 0
        let current = State(paused: engine.isPaused, buffering: engine.isBuffering,
                            finished: engine.isFinished, speed: model.speed, duration: duration)
        let position = engine.timePos.isFinite ? max(0, engine.timePos) : 0
        let now = ProcessInfo.processInfo.systemUptime
        let predicted = lastTime + (now - lastUpdate) * current.rate
        let tolerance = current.rate == 0 ? 0.01 : 0.6
        guard force || state != current || abs(predicted - position) > tolerance ||
                (current.rate > 0 && now - lastUpdate > 15) else { return }
        if state != current { state = current }
        lastTime = position
        lastUpdate = now
        metadata[MPMediaItemPropertyPlaybackDuration] = duration
        metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        metadata[MPNowPlayingInfoPropertyPlaybackRate] = current.rate
        metadata[MPNowPlayingInfoPropertyDefaultPlaybackRate] = current.speed
        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = metadata
        center.playbackState = current.finished ? .stopped : current.paused ? .paused :
            current.buffering ? .interrupted : .playing
    }

    func perform(_ action: Action) {
        guard let model, state != nil, !model.loadingStream else { return }
        let engine = model.player.engine
        switch action {
        case .play:
            if engine.isFinished { engine.seek(to: 0) }
            engine.play()
        case .pause: engine.pause()
        case .toggle: perform(engine.isPaused || engine.isFinished ? .play : .pause)
        case .position(let seconds):
            guard seconds.isFinite, engine.duration > 0 else { return }
            engine.seek(to: min(engine.duration, max(0, seconds)))
        case .skip(let seconds): perform(.position(engine.timePos + seconds))
        case .speed(let rate):
            guard Preferences.rates.contains(rate) else { return }
            model.setRate(rate)
        case .part(let step): model.navigatePage(offset: step)
        }
    }

    private func registerCommands() {
        let remote = MPRemoteCommandCenter.shared()
        bind(remote.playCommand) { _ in .play }
        bind(remote.pauseCommand) { _ in .pause }
        bind(remote.togglePlayPauseCommand) { _ in .toggle }
        bind(remote.changePlaybackPositionCommand) {
            ($0 as? MPChangePlaybackPositionCommandEvent).map { .position($0.positionTime) }
        }
        bind(remote.nextTrackCommand, enabled: model?.adjacentPage(1) != nil) { _ in .part(1) }
        bind(remote.previousTrackCommand, enabled: model?.adjacentPage(-1) != nil) { _ in .part(-1) }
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
