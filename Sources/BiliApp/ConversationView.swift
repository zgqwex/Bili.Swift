import BiliKit
import SwiftUI

/// Drafts and in-flight sends stay with their original recipient when switching conversations.
@MainActor
final class ChatComposer: ObservableObject {
    @Published var drafts: [Int64: String] = [:]
    @Published private(set) var sending = Set<Int64>()
    @Published private(set) var errors: [Int64: String] = [:]
    @Published private(set) var sent: [Int64: UUID] = [:]

    func send(to peer: Int64, account: Int64) {
        guard let draft = drafts[peer], !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.count <= 500, sending.insert(peer).inserted else { return }
        errors[peer] = nil
        Task {
            defer { sending.remove(peer) }
            do {
                try await BiliClient.shared.sendChat(draft, to: peer, account: account)
                if drafts[peer] == draft { drafts[peer] = nil }
                sent[peer] = UUID()
            } catch {
                errors[peer] = error.localizedDescription
            }
        }
    }
}

struct ConversationView: View {
    let account: Int64
    let session: ChatSession
    let refresh: UUID
    @ObservedObject var composer: ChatComposer
    let didRead: (Int64) async -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.controlActiveState) private var controlState
    @State private var messages: [ChatMessage] = []
    @State private var before: Int64?
    @State private var loading = false
    @State private var failure: String?
    @State private var retryBefore: Int64?
    @State private var receiptError = false
    @State private var readThrough: Int64 = 0
    @State private var retry = UUID()
    @State private var current = UUID()
    @FocusState private var focused: Bool

    private var peer: Int64 { session.id }
    private var visible: Bool {
        app.section == .messages && !app.showSettings && app.playback == nil && app.hasWindow && controlState != .inactive
    }
    private struct Load: Hashable {
        let refresh: UUID
        let retry: UUID
        let sent: UUID?
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CreatorLink(author: session.author) {
                    HStack {
                        CreatorAvatar(url: session.author.avatar, size: 28)
                        Text(session.author.name).font(.headline).lineLimit(1)
                    }
                }
                Spacer()
                if let url = URL(string: "https://message.bilibili.com/#whisper/mid\(peer)") {
                    Link("在网页查看", destination: url)
                }
            }.padding(14)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if loading {
                            ProgressView().controlSize(.small)
                        } else if let before {
                            Button("查看更早消息") { Task { await fetch(before: before, proxy: proxy) } }
                        } else if messages.isEmpty && failure == nil {
                            Text("暂无聊天记录").foregroundStyle(.secondary)
                        }
                        ForEach(messages) { message in
                            ChatBubble(message: message, outgoing: message.sender == account)
                                .id(message.id)
                        }
                        // Acknowledge only what was actually loaded while the conversation was visible.
                        if let last = messages.last, visible {
                            Color.clear.frame(height: 1)
                                .task(id: last.id) { await acknowledge(last.id) }
                        }
                    }.padding(16)
                }
                .task(id: Load(refresh: refresh, retry: retry, sent: composer.sent[peer])) {
                    await fetch(before: nil, proxy: proxy)
                }
                .task(id: visible) {
                    guard visible else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(20)) } catch { return }
                        if !loading && failure == nil && !composer.sending.contains(peer) {
                            await fetch(before: nil, proxy: proxy, polling: true)
                        }
                    }
                }
                if let failure {
                    HStack {
                        Text(failure)
                        Button("重试") {
                            if let retryBefore { Task { await fetch(before: retryBefore, proxy: proxy) } }
                            else { retry = UUID() }
                        }
                    }.font(.callout).padding(8)
                }
            }
            if receiptError {
                HStack {
                    Text("未能同步已读状态")
                    Button("重试") {
                        if let last = messages.last { Task { await acknowledge(last.id) } }
                    }
                }.font(.caption).padding(6)
            }
            Divider()
            input
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { current = UUID() }
        .onChange(of: visible) { if !visible { focused = false } }
    }

    private var input: some View {
        let text = composer.drafts[peer] ?? ""
        let sending = composer.sending.contains(peer)
        return VStack(alignment: .leading, spacing: 6) {
            if let error = composer.errors[peer] {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                TextField("发送私信…", text: Binding(
                    get: { composer.drafts[peer] ?? "" },
                    set: { composer.drafts[peer] = $0 }
                ), axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.plain).focused($focused)
                    .onExitCommand { focused = false }
                    .padding(9).background(Theme.windowBackground, in: RoundedRectangle(cornerRadius: 8))
                if text.count > 400 {
                    Text("\(text.count)/500").font(.caption).foregroundStyle(text.count > 500 ? Color.red : .secondary)
                }
                Button(sending ? "发送中…" : "发送") { composer.send(to: peer, account: account) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                    .disabled(!visible || sending || text.count > 500 || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("发送私信  ⌘↩")
            }
        }.padding(14).background(Theme.cardBackground)
    }

    private func fetch(before cursor: Int64?, proxy: ScrollViewProxy, polling: Bool = false) async {
        guard !Task.isCancelled, cursor == nil || !loading else { return }
        let id = UUID()
        current = id
        if !polling { loading = true }
        failure = nil
        defer { if current == id { loading = false } }
        do {
            let page = try await BiliClient.shared.chatHistory(with: peer, before: cursor, account: account)
            guard current == id, !Task.isCancelled else { return }
            if let cursor {
                let earlier = page.messages.filter { $0.id < cursor }
                messages = earlier + messages
                before = earlier.isEmpty ? nil : page.before
                proxy.scrollTo(cursor, anchor: .top)
            } else {
                let previous = messages.last?.id
                if let first = page.messages.first, messages.contains(where: { $0.id == first.id }) {
                    messages = messages.filter { $0.id < first.id } + page.messages
                } else {
                    messages = page.messages
                    before = page.before
                }
                if let end = messages.last?.id, !polling || previous != end {
                    proxy.scrollTo(end, anchor: .bottom)
                }
            }
        } catch {
            if current == id && !Task.isCancelled && !polling {
                retryBefore = cursor
                failure = error.localizedDescription
            }
        }
    }

    private func acknowledge(_ sequence: Int64) async {
        guard sequence > readThrough, visible, !Task.isCancelled else { return }
        if session.unread == 0, sequence <= (session.last?.id ?? 0) { return }
        do {
            try await BiliClient.shared.readChat(with: peer, through: sequence, account: account)
            readThrough = sequence
            receiptError = false
            await didRead(sequence)
        } catch {
            if !Task.isCancelled { receiptError = true }
        }
    }
}

private struct ChatBubble: View {
    let message: ChatMessage
    let outgoing: Bool

    var body: some View {
        HStack {
            if outgoing { Spacer(minLength: 56) }
            VStack(alignment: outgoing ? .trailing : .leading, spacing: 5) {
                Text(message.date.formatted(date: .numeric, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
                if let url = message.image {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit().frame(maxWidth: 230, maxHeight: 190)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else { Text(message.text).foregroundStyle(.secondary) }
                    }
                } else {
                    Text(message.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(outgoing ? Theme.accentBlue.opacity(0.15) : Theme.cardBackground,
                                    in: RoundedRectangle(cornerRadius: 11))
                }
            }
            if !outgoing { Spacer(minLength: 56) }
        }
    }
}
