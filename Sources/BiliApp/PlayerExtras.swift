import BiliKit
import BiliDanmaku
import BiliPlayer
import SwiftUI

private struct FontPicker: View {
    @Binding var name: String
    var body: some View {
        Picker("字体", selection: $name) {
            Text("系统字体").tag("")
            Text("苹方").tag("PingFangSC-Regular")
            Text("宋体").tag("Songti SC")
            Text("楷体").tag("Kaiti SC")
        }
    }
}

struct DanmakuOptions: ViewModifier {
    let view: DanmakuView
    @AppStorage("dm.scrolling") private var scrolling = true
    @AppStorage("dm.top") private var top = true
    @AppStorage("dm.bottom") private var bottom = true
    @AppStorage("dm.speed") private var speed = 1.0
    @AppStorage("dm.font") private var font = ""
    @AppStorage("dm.bold") private var bold = true
    @AppStorage("dm.outline") private var outline = false
    @Binding var show: Bool
    @Binding var opacity: Double
    @Binding var scale: Double

    func body(content: Content) -> some View {
        let style = DanmakuStyle(scrolling: scrolling, top: top, bottom: bottom, bold: bold,
                                 outline: outline, fontName: font, speed: speed)
        content
            .onChange(of: style, initial: true) { view.style = style }
            .popover(isPresented: $show) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("弹幕设置").font(.headline)
                    HStack {
                        Toggle("滚动", isOn: $scrolling)
                        Toggle("顶部", isOn: $top)
                        Toggle("底部", isOn: $bottom)
                    }
                    Slider(value: $opacity, in: 0.2...1) { Text("不透明度") }
                    Slider(value: $scale, in: 0.6...1.5, step: 0.1) { Text("字号缩放") }
                    Slider(value: $speed, in: 0.5...2, step: 0.25) { Text("速度 \(speed, specifier: "%.2f")×") }
                    FontPicker(name: $font)
                    HStack {
                        Toggle("加粗", isOn: $bold)
                        Toggle("描边", isOn: $outline)
                    }
                }.padding().frame(width: 280)
            }
    }
}

struct CaptionLayer: View {
    @ObservedObject var model: DetailModel
    let seconds: Double
    var compact = false
    @AppStorage("caption.enabled") private var enabled = false
    @AppStorage("caption.language") private var language = ""
    @AppStorage("caption.delay") private var delay = 0.0
    @AppStorage("caption.font") private var font = ""
    @AppStorage("caption.size") private var size = 22.0
    @AppStorage("caption.top") private var top = false
    @State private var timeline: SubtitleTimeline?
    @State private var error: String?

    var body: some View {
        let tracks = model.playerMetadata?.tracks ?? []
        let current = enabled ? tracks.first(where: { $0.code == language }) ?? tracks.first : nil
        let text = error ?? timeline?.text(at: seconds - delay) ?? ""
        let points = compact ? min(size, 15) : size
        ZStack {
            if current != nil && !text.isEmpty {
                Text(text)
                    .font(font.isEmpty ? .system(size: points, weight: .medium) : .custom(font, size: points))
                    .multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 6))
                    .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: top ? .top : .bottom)
        .padding(top ? .top : .bottom, compact ? 10 : top ? 48 : 78)
        .allowsHitTesting(false)
        .task(id: current) {
            timeline = nil
            error = nil
            guard let current else { return }
            do {
                let result = try await BiliClient.shared.captions(current)
                if !Task.isCancelled { timeline = result }
            } catch {
                if !Task.isCancelled { self.error = "字幕下载失败，请重新选择字幕" }
            }
        }
    }
}

private struct SubtitleOptions: View {
    @ObservedObject var model: DetailModel
    @AppStorage("caption.enabled") private var enabled = false
    @AppStorage("caption.language") private var language = ""
    @AppStorage("caption.delay") private var delay = 0.0
    @AppStorage("caption.font") private var font = ""
    @AppStorage("caption.size") private var size = 22.0
    @AppStorage("caption.top") private var top = false

    var body: some View {
        let tracks = model.playerMetadata?.tracks ?? []
        VStack(alignment: .leading, spacing: 12) {
            Toggle("显示字幕", isOn: $enabled)
            if tracks.isEmpty {
                Text(model.playerMetadata == nil ? "暂未取得字幕信息" : "本分集没有可用字幕").foregroundStyle(.secondary)
            } else {
                Picker("语言", selection: Binding(get: { tracks.contains(where: { $0.code == language }) ? language : tracks[0].code },
                                                set: { language = $0; enabled = true })) {
                    ForEach(tracks) { Text($0.title).tag($0.code) }
                }
            }
            FontPicker(name: $font)
            Slider(value: $size, in: 12...42, step: 1) { Text("字号 \(Int(size))") }
            Picker("位置", selection: $top) {
                Text("顶部").tag(true)
                Text("底部").tag(false)
            }.pickerStyle(.segmented)
            HStack {
                Stepper("延迟 \(delay, specifier: "%+.1f") 秒", value: $delay, in: -10...10, step: 0.1)
                Button("归零") { delay = 0 }
            }
        }.padding().frame(width: 280)
    }
}

struct SendDanmakuView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject var model: DetailModel
    @State private var text = ""
    @State private var mode = 1
    @State private var size = 25
    @State private var color = 0xffffff
    @State private var formatting = false
    @State private var wasTyping = false
    @State private var result: String?
    @State private var sending = false
    @State private var pausedSession: PlayerSession?
    @FocusState private var focus: Bool

    private var canSend: Bool {
        !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 100
    }

    var body: some View {
        HStack(spacing: 7) {
            Button {
                wasTyping = focus
                formatting.toggle()
            } label: {
                VStack(spacing: 1) {
                    Text("A").font(.system(size: 13, weight: .semibold))
                    Capsule().fill(Color.danmakuInk(color)).frame(width: 14, height: 3)
                        .overlay(Capsule().stroke(.white.opacity(0.45), lineWidth: 0.5))
                }
                .frame(width: 22, height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("弹幕字号、位置和颜色").accessibilityLabel("弹幕样式")
            .popover(isPresented: $formatting, arrowEdge: .bottom) {
                DanmakuFormatPanel(mode: $mode, size: $size, color: $color, draft: text)
            }
            .onChange(of: formatting) { _, visible in
                if !visible && wasTyping && !app.showSettings && !model.loadingStream { focus = true }
            }
            TextField("", text: $text)
                .textFieldStyle(.plain).focused($focus)
                .accessibilityLabel("输入弹幕")
                .overlay(alignment: .leading) {
                    if text.isEmpty && !focus {
                        Text("发弹幕…").foregroundStyle(.white.opacity(0.82)).allowsHitTesting(false)
                    }
                }
                .onSubmit { send() }
                .onExitCommand { focus = false }
                .onChange(of: focus || formatting) { _, active in edit(active) }
                .onChange(of: text) { if !text.isEmpty { result = nil } }
            if text.count >= 80 {
                Text("\(text.count)/100").monospacedDigit().font(.caption)
                    .foregroundStyle(text.count > 100 ? .red : .white).fixedSize()
            }
            Button(sending ? "发送中" : "发送") { send() }
                .buttonStyle(.plain).fixedSize().fontWeight(.semibold)
                .foregroundStyle(canSend ? Color.cyan : Color.white.opacity(0.55))
                .disabled(!canSend).accessibilityLabel("发送弹幕")
        }
        .font(.system(size: 12)).foregroundStyle(.white).environment(\.colorScheme, .dark)
        .padding(.horizontal, 11).frame(height: 30)
        .background(.black.opacity(0.54), in: Capsule())
        .overlay(Capsule().strokeBorder(focus || formatting ? Color.cyan : .white.opacity(0.32), lineWidth: 1))
        .background { if focus && !formatting { EditingBoundary { focus = false } } }
        .overlay(alignment: .bottom) {
            if let result {
                Text(result).font(.caption).foregroundStyle(.white).lineLimit(2)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
                    .offset(y: -38).allowsHitTesting(false)
                    .task(id: result) {
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { self.result = nil }
                    }
            }
        }
        .onChange(of: app.showSettings || model.loadingStream) { _, hidden in
            if hidden { formatting = false; focus = false }
        }
        .onDisappear { if focus || formatting { app.danmakuFocused = false } }
    }

    private func edit(_ active: Bool) {
        app.danmakuFocused = active
        let player = model.player
        if active {
            guard !player.engine.isPaused, !player.engine.isFinished, !model.loadingStream else { return }
            pausedSession = player
            player.engine.pause()
        } else {
            defer { pausedSession = nil }
            guard pausedSession === player, model.nowPlaying.model === model,
                  !model.loadingStream, !player.engine.isFinished else { return }
            player.engine.play()
        }
    }

    private func send() {
        guard canSend, let video = model.detail, !model.loadingStream else { return }
        guard let uid = app.user?.id else { result = "请先登录 B 站账号"; return }
        sending = true
        let seconds = model.player.engine.timePos
        let cid = model.currentCID
        Task { [text, mode, size, color] in
            defer { sending = false }
            do {
                try await BiliClient.shared.sendDanmaku(text, video: video, cid: cid, seconds: seconds, mode: mode,
                                                        size: size, color: color, account: uid)
                guard self.text == text else { return }
                self.text = ""
                focus = false
                result = "已发送 · " + TextFormat.durationText(seconds: Int(seconds))
            } catch { result = error.localizedDescription }
        }
    }
}

struct PlayerExtras: View {
    @ObservedObject var model: DetailModel
    @Binding var presented: Bool
    @State private var captions = false
    @State private var stats = false
    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(alignment: .trailing) {
            HStack(spacing: 8) {
                symbol("captions.bubble", "字幕") { captions.toggle() }
                    .popover(isPresented: $captions) { SubtitleOptions(model: model) }
                symbol("chart.bar", "播放统计") { stats.toggle() }
                symbol(app.miniWindow == nil ? "pip.enter" : "pip.exit", app.miniWindow == nil ? "置顶小窗" : "关闭小窗") {
                    if app.miniWindow != nil { app.closeMiniWindow() } else { openPanel() }
                }
            }
            if stats {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(model.player.statistics()).monospacedDigit().font(.caption)
                        .foregroundStyle(.white).padding(8).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .onChange(of: captions) { presented = captions }
        .onAppear {
            // Keep the same frame and Space across queue changes and player fallback.
            guard let window = app.miniWindow, app.playingID == model.bvid else { return }
            window.contentView = miniPlayer(model.player.engine, panel: window)
            window.title = panelTitle
        }
        .onChange(of: panelTitle) { if app.playingID == model.bvid { app.miniWindow?.title = panelTitle } }
    }

    private var panelTitle: String {
        model.privatePlay ? "无痕播放" : model.detail?.title ?? "哔哩助理"
    }

    private func symbol(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).foregroundStyle(.white).frame(width: 30, height: 30)
                .background(.black.opacity(0.5), in: Circle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }

    private func openPanel() {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 448, height: 252),
                             styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.title = panelTitle
        window.isMovableByWindowBackground = true
        window.contentView = miniPlayer(model.player.engine, panel: window)
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.contentMinSize = NSSize(width: 288, height: 162)
        window.center()
        window.orderFront(nil)
        app.miniWindow = window
    }

    private func miniPlayer<E: PlaybackEngine>(_ engine: E, panel: NSPanel) -> NSView {
        NSHostingView(rootView: MiniPlayer(engine: engine, model: model, close: { [weak panel] in panel?.close() }))
    }
}

private struct Mirror: NSViewRepresentable {
    let session: PlayerSession
    func makeNSView(context: Context) -> NSView { session.makeMirror() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct MiniPlayer<E: PlaybackEngine>: View {
    @ObservedObject var engine: E
    @ObservedObject var model: DetailModel
    let close: () -> Void
    @State private var hovered = false

    var body: some View {
        ZStack {
            Color.black
            Mirror(session: model.player)
            CaptionLayer(model: model, seconds: engine.timePos, compact: true)
            if model.loadingStream || engine.isBuffering {
                ProgressView().controlSize(.small)
            } else if let error = model.errorMessage ?? engine.lastError {
                Text(error).foregroundStyle(.white).lineLimit(2).padding()
            }
            if hovered {
                HStack {
                    Button { engine.seek(by: -10) } label: { Image(systemName: "gobackward.10") }
                    Button { engine.togglePause() } label: { Image(systemName: engine.isPaused ? "play.fill" : "pause.fill") }
                    Button { engine.seek(by: 10) } label: { Image(systemName: "goforward.10") }
                    Button(action: close) { Image(systemName: "pip.exit") }
                }.padding(10).background(.ultraThinMaterial, in: Capsule())
            }
        }.onHover { hovered = $0 }
    }
}
