import BiliDanmaku
import BiliKit
import BiliPlayer
import SwiftUI

@MainActor
final class DetailModel: ObservableObject {
    let bvid: String
    @Published private(set) var player: PlayerSession
    @Published private(set) var loadingStream = false
    @Published private(set) var loadingHint = ""
    @Published var speed = 1.0
    let danmakuView = DanmakuView()
    let nowPlaying: NowPlaying
    private let library: AccountLibrary
    private let account = BiliClient.shared.currentUser?.id

    @Published var detail: VideoDetail?
    @Published var playInfo: PlayInfo?
    @Published var currentQuality = "画质"
    @Published var currentCID: Int64 = 0 {
        didSet { if oldValue != currentCID { loadChapters() } }
    }
    @Published private(set) var chapters: [VideoChapter] = []
    enum ChapterSource: String {
        case player = "视频章节"
        case description = "视频简介分章"
        case assistant = "AI 分章"
    }
    private(set) var chapterSource: ChapterSource = .player
    @Published private(set) var playerMetadata: PlayerMetadata?
    private var chapterTask: Task<Void, Never>?
    @Published var errorMessage: String?
    @Published var isDanmakuVisible = true
    private var streamRequest = UUID()
    private var progressTask: Task<Void, Never>?
    private var danmakuTask: Task<Void, Never>?
    private var closed = false
    private var playbackVolume: Double
    @Published private(set) var volumeHint: Int?
    private var volumeHintTask: Task<Void, Never>?
    private let primaryUsesSystem: Bool
    private let mpvOptions: MPVOptions
    private let preferredQuality: Int?
    private let preferredCodec: VideoCodec

    private weak var app: AppModel?
    let queue: VideoQueue?
    let privatePlay: Bool
    @Published var related: [VideoCard] = []
    @Published var relatedError: String?

    init(bvid: String, app: AppModel) {
        self.app = app
        self.privatePlay = app.privatePlay
        self.queue = app.playbackQueue
        let nowPlaying = app.nowPlaying
        let library = app.library
        self.nowPlaying = nowPlaying
        self.bvid = bvid
        self.library = library
        let defaults = UserDefaults.standard
        let volume = defaults.object(forKey: Preferences.volume) as? Double ?? 100
        playbackVolume = CommandLine.arguments.contains("--mute") ? 0 : min(PlaybackVolume.boostMax, max(0, volume))
        mpvOptions = Preferences.mpvOptions(defaults)
        let quality = defaults.integer(forKey: Preferences.quality)
        preferredQuality = quality > 0 ? quality : nil
        preferredCodec = VideoCodec(rawValue: defaults.string(forKey: Preferences.codec) ?? "") ?? .automatic
        let session = PlayerSession(preferSystem: defaults.bool(forKey: "BiliSwift.useSystemPlayer"), mpvOptions: mpvOptions)
        primaryUsesSystem = session.usesSystemPlayer
        player = session
        let rate = defaults.double(forKey: Preferences.speed)
        speed = Preferences.rates.contains(rate) ? rate : 1
        player.engine.setSpeed(speed)
        player.engine.setVolume(playbackVolume)
        isDanmakuVisible = defaults.object(forKey: Preferences.danmaku) as? Bool ?? true
        danmakuView.isEnabled = isDanmakuVisible
        danmakuView.clock = { [weak self] in
            guard let self else { return 0 }
            return self.player.currentSeconds(rate: self.speed)
        }
    }

    func load() async {
        guard !closed else { return }
        nowPlaying.attach(self)
        errorMessage = nil
        do {
            let detail = try await BiliClient.shared.videoDetail(bvid: bvid)
            guard !closed, !Task.isCancelled else { return }
            self.detail = detail
            let resume = UserDefaults.standard.object(forKey: "BiliSwift.resume") as? Bool ?? true
            let saved = resume && !privatePlay ? await library.resume(detail) : nil
            guard !closed, !Task.isCancelled else { return }
            guard let page = detail.pages.first(where: { $0.id == saved?.cid }) ?? detail.pages.first else {
                throw BiliError.decode("视频没有可播放的分集")
            }
            var start = saved?.cid == page.id ? saved?.resumeSeconds : nil
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--start"), args.indices.contains(i + 1),
               let seconds = Double(args[i + 1]), seconds.isFinite && seconds >= 0 { start = seconds }
            if !privatePlay { startProgressReporting() }
            await loadStreams(page: page, start: start)
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func loadChapters() {
        chapterTask?.cancel()
        playerMetadata = nil
        chapterSource = .player
        chapters = []
        guard let detail, let page = detail.pages.first(where: { $0.id == currentCID }) else { return }
        // A multi-part video's shared description cannot safely be mapped to a specific CID.
        if detail.pages.count == 1 {
            let times = VideoChapter.timecodes(in: detail.description, duration: page.durationSeconds)
            if times.count >= 2 {
                chapterSource = .description
                chapters = times
            }
        }
        chapterTask = Task { [weak self] in
            guard let info = try? await BiliClient.shared.playerMetadata(detail: detail, cid: page.id),
                  !Task.isCancelled, let self, !self.closed, self.currentCID == page.id else { return }
            self.playerMetadata = info
            let items = VideoChapter.normalized(info.chapters, duration: page.durationSeconds)
            if !items.isEmpty {
                self.chapterSource = .player
                self.chapters = items
            }
        }
    }

    func useAssistantChapters(_ items: [VideoChapter], cid: Int64) {
        guard !closed, cid == currentCID, !items.isEmpty, chapters.isEmpty || chapterSource == .assistant else { return }
        chapterSource = .assistant
        chapters = items
    }

    func setRate(_ value: Double) {
        speed = value
        player.engine.setSpeed(value)
        nowPlaying.update(force: true)
    }

    @Published private(set) var muted = false

    func toggleMute() {
        clearVolumeHint()
        muted.toggle()
        player.engine.setVolume(muted ? 0 : playbackVolume)
    }

    func jumpChapter(_ direction: Int) {
        let now = player.engine.timePos
        let marker = direction > 0 ? chapters.first { Double($0.timestamp) > now + 0.1 }
                                   : chapters.last { Double($0.timestamp) < now - 1 }
        if let marker { player.engine.seek(to: Double(marker.timestamp)) }
    }

    func toggleDanmaku() {
        isDanmakuVisible.toggle()
        danmakuView.isEnabled = isDanmakuVisible
    }

    func adjacentPage(_ offset: Int) -> VideoPage? {
        guard let pages = detail?.pages, let index = pages.firstIndex(where: { $0.id == currentCID }),
              pages.indices.contains(index + offset) else { return nil }
        return pages[index + offset]
    }

    func loadRelated() async {
        relatedError = nil
        do {
            let cards = try await BiliClient.shared.relatedVideos(bvid)
            guard !closed, !Task.isCancelled else { return }
            related = cards
        } catch {
            if !Task.isCancelled { relatedError = error.localizedDescription }
        }
    }

    var activeQueue: VideoQueue? { queue ?? detail?.season }

    func canNavigate(_ offset: Int) -> Bool {
        adjacentPage(offset) != nil || activeQueue?.neighbor(of: bvid, offset: offset) != nil
    }

    func play(_ card: VideoCard, in list: VideoQueue) {
        guard !closed, app?.playingID == bvid, card.id != bvid else { return }
        app?.openVideo(card.id, queue: list, privately: privatePlay)
    }

    func navigatePage(offset: Int) {
        guard !closed, !loadingStream else { return }
        if let page = adjacentPage(offset) {
            Task { await selectPage(page) }
        } else if let list = activeQueue, let card = list.neighbor(of: bvid, offset: offset) {
            play(card, in: list)
        }
    }

    func selectPage(_ page: VideoPage) async {
        saveProgress(report: true)
        await loadStreams(page: page)
    }

    func playNextPartIfNeeded(nextPart: Bool) async {
        guard !closed, !loadingStream, player.engine.isFinished, app?.playingID == bvid else { return }
        if nextPart, let page = adjacentPage(1) {
            await selectPage(page)
        } else if let list = activeQueue, (queue != nil || nextPart), let card = list.neighbor(of: bvid, offset: 1) {
            play(card, in: list)
        } else if UserDefaults.standard.bool(forKey: "BiliSwift.continueRelated"), let first = related.first {
            play(first, in: VideoQueue("相关推荐", videos: related))
        }
    }

    func selectQuality(_ quality: Int) async {
        guard !loadingStream, let option = playInfo?.qualities.first(where: { $0.id == quality }),
              option.restriction == nil, option.label != currentQuality,
              let page = detail?.pages.first(where: { $0.id == currentCID }) else { return }
        let seconds = player.engine.timePos
        saveProgress(report: false)
        await loadStreams(page: page, quality: quality, start: seconds)
    }

    func retry() async {
        if let page = detail?.pages.first(where: { $0.id == currentCID }) {
            let saved = privatePlay ? nil : library.record(for: bvid)
            await loadStreams(page: page, start: saved?.cid == currentCID ? saved?.resumeSeconds : nil)
        } else {
            await load()
        }
    }

    private func loadStreams(page: VideoPage, quality: Int? = nil, start: Double? = nil) async {
        guard !closed else { return }
        let token = UUID()
        streamRequest = token
        nowPlaying.reset(self)
        if loadingStream || player.engine.lastError != nil || player.usesSystemPlayer != primaryUsesSystem {
            replacePlayer(system: primaryUsesSystem)
        } else {
            player.engine.stop()
        }
        loadingStream = true
        loadingHint = ""
        defer { if token == streamRequest { loadingStream = false } }
        currentCID = page.id
        playInfo = nil
        errorMessage = nil
        danmakuTask?.cancel()
        danmakuView.load(items: [])
        danmakuTask = Task { [weak self] in
            let segments = try? await BiliClient.shared.danmakuSegments(cid: page.id, durationSeconds: page.durationSeconds)
            guard let segments, !Task.isCancelled, self?.streamRequest == token else { return }
            self?.danmakuView.load(items: segments.flatMap(DanmakuDecoder.decode))
        }

        // Try the selected track's own mirrors before requesting a muxed MP4.
        // A failed DASH request must not change the user's player preference.
        let modes = primaryUsesSystem ? [true] : [false, true]
        var failure = "当前视频没有可用的播放流"
        for system in modes {
            guard token == streamRequest, !Task.isCancelled else { return }
            if system != player.usesSystemPlayer {
                loadingHint = "正在切换到系统播放器…"
                replacePlayer(system: system)
            }
            do {
                let target = (system && !primaryUsesSystem) ? nil : (quality ?? preferredQuality)
                let info = try await BiliClient.shared.playInfo(bvid: bvid, cid: page.id,
                    preferredQuality: target, progressive: system)
                guard token == streamRequest, !Task.isCancelled else { return }
                guard let video = info.preferredVideo(quality: target, codec: preferredCodec) else { continue }
                playInfo = info
                currentQuality = video.qualityLabel
                let audio = info.audioStreams.first
                let urls = ([video.url] + video.backupURLs).prefix(3)
                for (index, url) in urls.enumerated() {
                    if index > 0 {
                        loadingHint = "正在尝试备用线路…"
                        replacePlayer(system: system)
                    }
                    let session = player
                    session.play(videoURL: url, audioURL: audio?.url,
                                 audioBackups: audio?.backupURLs ?? [], startSeconds: start)
                    if try await session.waitForPlayback() {
                        guard token == streamRequest, !Task.isCancelled else { return }
                        nowPlaying.start(self, page: page)
                        return
                    }
                    guard token == streamRequest, !Task.isCancelled else { return }
                    failure = session.engine.lastError ?? "连接视频线路超时"
                    session.engine.stop()
                }
            } catch {
                guard token == streamRequest, !Task.isCancelled else { return }
                failure = error.localizedDescription
            }
        }
        errorMessage = failure
    }

    func stepVolume(up: Bool, boost: Bool = true) {
        guard !closed, player.videoView.window?.attachedSheet == nil else { return }
        // Engine notifications can lag behind consecutive key presses.
        if !boost && up && playbackVolume >= 100 { return }
        let target = PlaybackVolume.stepped(from: playbackVolume, increasing: up, systemPlayer: player.usesSystemPlayer)
        changeVolume(target)
        volumeHint = Int(target)
        volumeHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            self?.volumeHint = nil
        }
    }

    private func clearVolumeHint() {
        volumeHintTask?.cancel()
        volumeHintTask = nil
        if volumeHint != nil { volumeHint = nil }
    }

    // Only a user edit should overwrite the preference. A silent launch or
    // AVPlayer's 100% cap must not erase the mpv setting.
    func changeVolume(_ value: Double) {
        guard !closed, value.isFinite else { return }
        clearVolumeHint()
        muted = false
        let chosen = min(player.usesSystemPlayer ? PlaybackVolume.normalMax : PlaybackVolume.boostMax, max(0, value.rounded()))
        applyVolumePreference(chosen)
        UserDefaults.standard.set(chosen, forKey: Preferences.volume)
    }

    func applyVolumePreference(_ value: Double) {
        guard !closed, value.isFinite else { return }
        muted = false
        playbackVolume = min(PlaybackVolume.boostMax, max(0, value))
        player.engine.setVolume(playbackVolume)
    }

    private func replacePlayer(system: Bool) {
        clearVolumeHint()
        player.shutdown()
        player = PlayerSession(preferSystem: system, mpvOptions: mpvOptions)
        player.engine.setVolume(muted ? 0 : playbackVolume)
        player.engine.setSpeed(speed)
    }

    private func startProgressReporting() {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                guard let self else { return }
                tick += 1
                self.saveProgress(report: tick.isMultiple(of: 3))
            }
        }
    }

    func saveProgress(report: Bool) {
        guard !privatePlay, !loadingStream, !closed, let detail, let page = detail.pages.first(where: { $0.id == currentCID }),
              player.engine.isFileLoaded, player.engine.timePos.isFinite, player.engine.timePos >= 1 else { return }
        let seconds = Int(player.engine.timePos)
        let length = player.engine.duration
        let duration = length.isFinite && length > 0 ? Int(length) : page.durationSeconds
        library.remember(detail.card, page: page, seconds: seconds, duration: duration)
        guard report, let account, BiliClient.shared.currentUser?.id == account else { return }
        Task {
            guard BiliClient.shared.currentUser?.id == account else { return }
            try? await BiliClient.shared.reportProgress(aid: detail.aid, cid: page.id, progressSeconds: seconds)
        }
    }

    func teardown() {
        guard !closed else { return }
        saveProgress(report: true)
        closed = true
        nowPlaying.detach(self)
        streamRequest = UUID()
        progressTask?.cancel()
        danmakuTask?.cancel()
        chapterTask?.cancel()
        clearVolumeHint()
        danmakuView.stop()
        player.shutdown()
    }
}
