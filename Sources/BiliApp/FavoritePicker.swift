import BiliKit
import SwiftUI

struct FavoritePicker: View {
    @EnvironmentObject private var library: AccountLibrary
    @Environment(\.dismiss) private var dismiss
    let card: VideoCard
    @State private var selection: AccountLibrary.Selection?
    @State private var checked = Set<Int64>()
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("收藏到", systemImage: "star").font(Theme.title(17))
            Text(card.title).lineLimit(2).foregroundStyle(.secondary)
            Divider()
            if let selection {
                if selection.folders.isEmpty {
                    Text("请先在 B 站创建收藏夹。")
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(selection.folders) { folder in
                                Toggle(isOn: Binding(
                                    get: { checked.contains(folder.mediaID) },
                                    set: { on in
                                        if on { checked.insert(folder.mediaID) }
                                        else { checked.remove(folder.mediaID) }
                                    }
                                )) {
                                    HStack {
                                        Text(folder.title).lineLimit(1)
                                        Spacer()
                                        Text("\(folder.count)").monospacedDigit().foregroundStyle(.secondary)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .padding(.vertical, 6)
                            }
                        }.padding(.horizontal, 3)
                    }
                    .frame(height: min(288, CGFloat(selection.folders.count) * 38))
                    .disabled(saving)
                    Text("取消勾选并保存，会从对应的 B 站收藏夹移除视频。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if error == nil {
                ProgressView("正在读取收藏夹…").frame(maxWidth: .infinity)
            }
            if let error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                if selection == nil { Button("重试") { Task { await load() } } }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction).disabled(saving)
                Button(saving ? "保存中…" : "保存") {
                    guard let selection else { return }
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            try await library.save(selection, in: checked)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(saving || selection == nil || selection?.original == checked)
            }
        }
        .padding(22).frame(width: 390)
        .interactiveDismissDisabled(saving)
        .task { await load() }
    }

    private func load() async {
        error = nil
        do {
            let result = try await library.selection(for: card)
            checked = result.original
            selection = result
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
