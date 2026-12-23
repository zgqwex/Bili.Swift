import BiliPlayer
import SwiftUI
import UniformTypeIdentifiers

enum FrameAction: String, CaseIterable {
    case clipboard = "复制到剪贴板"
    case save = "保存为 PNG…"
    case both = "保存并复制…"
}

struct VideoActions: View {
    @ObservedObject var model: DetailModel
    @AppStorage(Preferences.backward) private var backward = 10
    @AppStorage(Preferences.forward) private var forward = 10
    @ObservedObject var snapshot: FrameCapture

    var body: some View {
        Group {
            Button { model.nowPlaying.perform(.skip(-Double(backward))) } label: {
                Image(systemName: "gobackward")
            }.help("快退 \(backward) 秒  ←")
            Button { model.nowPlaying.perform(.skip(Double(forward))) } label: {
                Image(systemName: "goforward")
            }.help("快进 \(forward) 秒  →")
            Button { snapshot.take(model) } label: {
                Image(systemName: snapshot.captured ? "checkmark" : "camera")
            }
            .disabled(snapshot.saving)
            .help("视频截图  ⇧⌘S")
        }.disabled(model.loadingStream || model.detail == nil)
    }
}

@MainActor
final class FrameCapture: ObservableObject {
    @Published private(set) var captured = false
    @Published private(set) var saving = false
    @Published var error: String?

    func take(_ model: DetailModel) {
        take(model.player, name: model.bvid)
    }

    func take(_ player: PlayerSession, name: String) {
        Task { await capture(player, name: name) }
    }

    private func capture(_ player: PlayerSession, name: String) async {
        guard !saving else { return }
        guard let frame = player.currentFrame() else {
            error = "暂时没有可用的视频帧，请在画面出现后重试。"
            return
        }
        let action = FrameAction(rawValue: UserDefaults.standard.string(forKey: Preferences.screenshot) ?? "") ?? .clipboard
        saving = true
        defer { saving = false }
        if action != .clipboard {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "\(name)-\(Int(max(0, player.engine.timePos)))s.png"
            guard await panel.begin() == .OK, let url = panel.url else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    guard let data = NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:])
                    else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: url, options: .atomic)
                }.value
            } catch { self.error = error.localizedDescription; return }
        }
        if action != .save {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            guard pasteboard.writeObjects([NSImage(cgImage: frame, size: .zero)]) else {
                error = "无法写入剪贴板。"
                return
            }
        }
        captured = true
        try? await Task.sleep(for: .seconds(1))
        captured = false
    }
}
