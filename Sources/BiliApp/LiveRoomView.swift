import BiliDanmaku
import BiliKit
import BiliPlayer
import SwiftUI

struct LiveRoomView: View {
    @EnvironmentObject private var app: AppModel
    @StateObject private var model: LivePlayback
    @StateObject private var snapshot = FrameCapture()
    @AppStorage(Preferences.volume) private var volume = 100.0

    init(roomID: Int64) { _model = StateObject(wrappedValue: LivePlayback(roomID)) }

    var body: some View {
        VStack(spacing: 0) {
            if !app.videoFullScreen { header }
            HStack(spacing: 0) {
                video
                if showChat {
                    LiveChatView(chat: model.chat).frame(width: 294)
                }
            }
        }
        .background {
            if let player = model.player, model.loading.isEmpty, model.showDanmaku || showChat {
                LiveChatConnection(model: model, chat: model.chat).id(ObjectIdentifier(player))
            }
        }
        .task(id: model.request) { await model.run(app.nowPlaying) }
        .task(id: model.request) { await model.loadInfo() }
        .onChange(of: volume) { _, value in model.applyVolume(value) }
        .onDisappear { model.teardown() }
        .focusedSceneValue(\.captureFrame, snapshot.saving || app.showSettings || !model.loading.isEmpty ? nil : capture)
        .alert("截图失败", isPresented: Binding(get: { snapshot.error != nil },
                                          set: { if !$0 { snapshot.error = nil } })) {
            Button("好") {}
        } message: { Text(snapshot.error ?? "") }
    }

    private var showChat: Bool { model.showChat && !app.videoFullScreen && model.loading.isEmpty && model.problem == nil }

    private func capture() {
        if let player = model.player { snapshot.take(player, name: "live-\(model.roomID)") }
    }

    private var video: some View {
        ZStack {
            Color.black
            if let player = model.player {
                surface(player.engine, player: player).id(ObjectIdentifier(player))
            }
            if let problem = model.problem {
                VStack(spacing: 16) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.largeTitle)
                    Text(problem).font(.headline)
                    HStack {
                        Button("重新连接") { model.restart() }
                        Link("在 B 站打开", destination: LiveLink.url(model.roomID))
                    }
                }.padding().environment(\.colorScheme, .dark).foregroundStyle(.white)
            } else if !model.loading.isEmpty {
                Color.black.opacity(0.7)
                ProgressView(model.loading).environment(\.colorScheme, .dark)
            }
            if app.videoFullScreen {
                Button("退出视频全屏") { app.exitVideoFullScreen() }
                    .keyboardShortcut(.cancelAction).frame(width: 0, height: 0).clipped().opacity(0)
                if model.problem != nil || !model.loading.isEmpty {
                    VStack {
                        HStack {
                            Button("退出全屏") { app.exitVideoFullScreen() }.padding()
                            Spacer()
                        }
                        Spacer()
                    }.environment(\.colorScheme, .dark)
                }
            }
        }.clipped()
    }

    private func surface<E: PlaybackEngine>(_ engine: E, player: PlayerSession) -> AnyView {
        AnyView(LiveSurface(engine: engine, player: player, model: model))
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let host = model.host {
                CreatorLink(author: host) { CreatorAvatar(url: host.avatar, size: 42) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title).font(Theme.title()).lineLimit(1).help(model.title)
                HStack(spacing: 10) {
                    if let host = model.host { Text(host.name).fontWeight(.medium) }
                    if let room = model.room {
                        if !room.area.isEmpty { Text(room.area) }
                        if room.popularity > 0 {
                            Label(TextFormat.count(room.popularity), systemImage: "flame.fill").help("人气")
                        }
                    }
                    Text("房间号 \(String(model.roomID))")
                }.lineLimit(1).foregroundStyle(Theme.textSecondary).font(.caption)
            }
            Spacer()
            if let host = model.host { FollowButton(mid: host.id) }
            Button(action: capture) { Image(systemName: snapshot.captured ? "checkmark" : "camera") }
                .disabled(snapshot.saving || !model.loading.isEmpty).help("直播截图  ⇧⌘S")
            Button { model.showChat.toggle() } label: {
                Image(systemName: model.showChat ? "sidebar.right" : "bubble.left.and.bubble.right")
            }.help(model.showChat ? "收起直播聊天" : "显示直播聊天")
            ShareLink(item: LiveLink.url(model.roomID)) { Image(systemName: "square.and.arrow.up") }
            Link(destination: LiveLink.url(model.roomID)) { Image(systemName: "arrow.up.right.square") }
                .help("在浏览器打开直播间")
        }.padding(.horizontal, 18).frame(height: 68)
    }
}

private struct LiveSurface<E: PlaybackEngine>: View {
    @ObservedObject var engine: E
    let player: PlayerSession
    @ObservedObject var model: LivePlayback
    @EnvironmentObject private var app: AppModel
    @AppStorage(Preferences.area) private var area = 1.0
    @AppStorage("BiliSwift.dmOpacity") private var opacity = 0.9
    @AppStorage("BiliSwift.dmScale") private var scale = 1.0
    @State private var visible = true
    @State private var choosing = false
    @State private var pointerInBar = false
    @State private var dragging = false
    @State private var hide: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottom) {
            MPVPlayerSurface(session: player)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { app.toggleVideoFullScreen(in: app.mainWindow) }
                .onTapGesture { if model.loading.isEmpty { engine.togglePause() } }
            if model.showDanmaku && model.loading.isEmpty {
                GeometryReader { proxy in
                    DanmakuSurface(view: model.chat.overlay)
                        .frame(height: max(0, proxy.size.height - 66) * min(1, max(0.25, area)))
                        .onAppear { model.chat.overlay.start() }
                        .onDisappear { model.chat.overlay.stop() }
                        .onChange(of: scale, initial: true) { _, value in model.chat.overlay.fontScale = value }
                        .onChange(of: opacity, initial: true) { _, value in model.chat.overlay.opacity = value }
                }.allowsHitTesting(false)
            }
            if model.loading.isEmpty && engine.isBuffering && !engine.isPaused {
                ProgressView("正在缓冲…").environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
            }
            if model.loading.isEmpty && (visible || engine.isPaused || dragging || model.volumeHint || pointerInBar || choosing) {
                controls
                    .onHover { inside in pointerInBar = inside; reveal() }
            }
        }
        .onAppear { reveal() }
        .onChange(of: model.loading) { reveal() }
        .onChange(of: app.videoFullScreen) { reveal() }
        .onChange(of: engine.isPaused) { reveal() }
        .onReceive(app.nowPlaying.revealControls) { reveal() }
        .onContinuousHover { phase in if case .active = phase { reveal() } }
        .onDisappear { hide?.cancel() }
    }

    private func reveal() {
        visible = true
        hide?.cancel()
        hide = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { visible = false }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { engine.togglePause() } label: {
                Image(systemName: engine.isPaused ? "play.fill" : "pause.fill").frame(width: 26)
            }.help(engine.isPaused ? "继续播放（空格）" : "暂停（空格）")
            HStack(spacing: 6) {
                Circle().fill(engine.isPaused ? Color.gray : Theme.accentPink).frame(width: 8, height: 8)
                Text(engine.isPaused ? "已暂停" : "直播中").font(.headline)
            }
            Button { model.restart() } label: { Label("回到直播", systemImage: "arrow.clockwise") }
                .help("重新连接到当前直播进度")
            Button { model.showDanmaku.toggle() } label: {
                Text("弹").bold().foregroundStyle(model.showDanmaku ? .white : Color.cyan)
                    .frame(width: 30, height: 30).background(Color.cyan.opacity(model.showDanmaku ? 0.8 : 0.18), in: Circle())
            }.help(model.showDanmaku ? "关闭直播弹幕（D）" : "开启直播弹幕（D）")
            Spacer(minLength: 0)
            if let note = model.note { Text(note).font(.caption).lineLimit(1).layoutPriority(-1) }
            if let stream = model.stream {
                PlayerChoiceButton(name: "直播画质", title: stream.label(model.quality),
                                   options: stream.qualities.map(stream.label),
                                   onPresent: { choosing = $0; reveal() }) { index in
                    let quality = stream.qualities[index]
                    if quality != model.quality { model.restart(quality: quality) }
                }
            }
            Button { model.toggleMute() } label: {
                Image(systemName: model.actualVolume == 0 ? "speaker.slash" : "speaker.wave.2")
                    .frame(width: 22)
                    .overlay(alignment: .topTrailing) {
                        if model.actualVolume > 100 {
                            Image(systemName: "plus").font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.black).frame(width: 11, height: 11)
                                .background(.cyan, in: Circle()).offset(x: 5, y: -4)
                        }
                    }
            }.help(model.muted ? "取消静音（M）" : "静音（M）")
            PlayerSlider(kind: .volume, value: model.actualVolume, maximum: 100, active: $dragging,
                         showHint: model.volumeHint, apply: model.changeVolume).frame(width: 92)
            if !app.videoFullScreen {
                Button { app.mainWindow?.toggleFullScreen(nil) } label: {
                    Image(systemName: app.pageFullScreen ? "macwindow.on.rectangle" : "macwindow")
                }.help("页面全屏")
            }
            Button { app.toggleVideoFullScreen(in: app.mainWindow) } label: {
                Image(systemName: app.videoFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }.help(app.videoFullScreen ? "退出视频全屏（Esc 或 F）" : "视频全屏（F 或双击画面）")
        }
        .buttonStyle(.plain).foregroundStyle(.white).environment(\.colorScheme, .dark)
        .padding(.horizontal, 18).padding(.bottom, 16).padding(.top, 42)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
    }
}
