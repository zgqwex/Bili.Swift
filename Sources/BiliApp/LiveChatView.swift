import BiliDanmaku
import BiliKit
import BiliPlayer
import SwiftUI

@MainActor
final class LiveChat: ObservableObject {
    struct Line: Identifiable {
        let id: Int64
        let message: LiveChatMessage
    }

    let overlay = DanmakuView(frame: .zero)
    @Published private(set) var lines = [Line]()
    @Published private(set) var connected = false
    @Published private(set) var failed = false
    @Published var retry = UUID()
    private var generation = UUID()
    private var serial: Int64 = 0
    private var pending: [LiveChatMessage] = []
    private var flush: Task<Void, Never>?

    func resetOverlay() {
        generation = UUID()
        flush?.cancel()
        flush = nil
        pending = []
        overlay.load(items: [])
        connected = false
    }

    func listen(_ model: LivePlayback) async {
        guard let stream = model.stream, let player = model.player else { return }
        resetOverlay()
        let token = generation
        failed = false
        overlay.clock = { [weak player] in player?.currentSeconds() ?? 0 }
        for attempt in 0...1 {
            do {
                try await BiliClient.shared.receiveLiveChat(room: stream.roomID) { [weak self, weak model] batch in
                    await self?.receive(batch, model: model, token: token)
                }
                return
            } catch {
                guard !Task.isCancelled, token == generation else { return }
                connected = false
                if attempt == 0 {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled, token == generation else { return }
                } else { failed = true }
            }
        }
    }

    private func receive(_ batch: [LiveChatMessage], model: LivePlayback?, token: UUID) {
        guard !Task.isCancelled, token == generation else { return }
        if !connected { connected = true }
        guard !batch.isEmpty else { return }
        pending.append(contentsOf: batch.suffix(40))
        if pending.count > 40 { pending.removeFirst(pending.count - 40) }
        guard flush == nil else { return }
        flush = Task { [weak self, weak model] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, token == generation, let model, let player = model.player else { return }
            self.flush = nil
            let fresh = pending.map { message in
                self.serial += 1
                return Line(id: self.serial, message: message)
            }
            pending.removeAll(keepingCapacity: true)
            lines = Array((lines + fresh).suffix(150))
            guard model.showDanmaku, !player.engine.isPaused, !player.engine.isBuffering else { return }
            let time = player.currentSeconds()
            guard time.isFinite, time >= 0, time < 1e10 else { return }
            overlay.appendLive(fresh.suffix(6).map { line in
                DanmakuItem(id: line.id, timeMs: Int(time * 1000), text: String(line.message.text.prefix(80)),
                             color: line.message.color, mode: .scroll, fontSize: 22)
            })
        }
    }
}

struct LiveChatView: View {
    @ObservedObject var chat: LiveChat
    @State private var follow = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Circle().fill(chat.connected ? Color.green : Color.secondary).frame(width: 7, height: 7)
                Text("直播聊天").font(Theme.title(14))
                Spacer()
                if chat.failed {
                    Button("重新连接") { chat.retry = UUID() }
                } else {
                    Button { follow.toggle() } label: {
                        Label(follow ? "暂停滚动" : "回到最新", systemImage: follow ? "pause" : "arrow.down")
                    }.buttonStyle(.plain).foregroundStyle(Theme.accentBlue).font(.caption)
                }
            }.padding(.horizontal, 15).frame(height: 46)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(chat.lines) { line in
                            (Text(line.message.author + "  ").foregroundColor(Theme.accentBlue).fontWeight(.medium)
                                + Text(line.message.text).foregroundColor(Theme.textPrimary))
                                .font(Theme.body()).lineSpacing(3).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Color.clear.frame(height: 1).id("latest")
                    }.padding(14)
                }
                .onChange(of: chat.lines.last?.id, initial: true) {
                    if follow { reader.scrollTo("latest", anchor: .bottom) }
                }
                .onChange(of: follow) { if follow { reader.scrollTo("latest", anchor: .bottom) } }
                .overlay {
                    if chat.lines.isEmpty {
                        Text(chat.failed ? "弹幕连接失败" : chat.connected ? "还没有收到弹幕" : "正在连接弹幕…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .background(Theme.windowBackground)
    }
}

struct LiveChatConnection: View {
    @ObservedObject var model: LivePlayback
    @ObservedObject var chat: LiveChat

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .task(id: chat.retry) { await chat.listen(model) }
            .onDisappear { chat.resetOverlay() }
    }
}
