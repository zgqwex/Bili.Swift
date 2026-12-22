import BiliKit
import SwiftUI

private extension InboxCategory {
    var title: String {
        switch self {
        case .reply: "回复我的"
        case .at: "@ 我的"
        case .like: "收到的赞"
        case .system: "系统通知"
        case .chat: "私信"
        }
    }
}

struct InboxTabs: View {
    @ObservedObject var overview: AccountOverview
    @Binding var selection: InboxCategory

    var body: some View {
        HStack(spacing: 6) {
            ForEach(InboxCategory.allCases, id: \.self) { kind in
                let active = selection == kind
                Button { selection = kind } label: {
                    HStack(spacing: 5) {
                        Text(kind.title).font(.system(size: 13, weight: active ? .semibold : .regular))
                        UnreadBadge(count: overview.unread[kind, default: 0])
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .foregroundStyle(active ? Theme.accentBlue : Theme.textSecondary)
                    .background(active ? Theme.accentBlue.opacity(0.12) : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}

struct UnreadBadge: View {
    let count: Int
    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : String(count))
                .font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                .background(Color(red: 0.82, green: 0.14, blue: 0.29), in: Capsule())
                .accessibilityLabel("\(count) 条未读")
        }
    }
}

struct InboxView: View {
    let account: Int64
    let overview: AccountOverview
    let category: InboxCategory
    let refresh: UUID
    @State private var notices: [InboxNotice] = []
    @State private var cursor: NoticeCursor?
    @State private var sessions: [ChatSession] = []
    @State private var offset: Int64?
    @State private var selection: ChatSession?
    @State private var acknowledged: [Int64: Int64] = [:]
    @State private var loading = false
    @State private var error: String?
    @State private var retryFirst = true
    @State private var request = UUID()
    @ObservedObject var composer: ChatComposer

    private struct LoadID: Hashable {
        let category: InboxCategory
        let refresh: UUID
    }

    var body: some View {
        Group {
            if category == .chat {
                HStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(sessions) { session in row(session) }
                            footer(empty: sessions.isEmpty, more: offset != nil)
                        }.padding(10)
                    }.frame(width: 286)
                    Divider()
                    if let selection {
                        let session = sessions.first { $0.id == selection.id } ?? selection
                        ConversationView(account: account, session: session, refresh: refresh, composer: composer) { sequence in
                            acknowledged[selection.id] = sequence
                            await overview.refreshUnread()
                        }
                        .id(selection.id)
                    } else {
                        ContentUnavailableView("选择一个会话", systemImage: "bubble.left.and.bubble.right")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(notices) { notice in NoticeCard(notice: notice, category: category) }
                        footer(empty: notices.isEmpty, more: cursor != nil)
                    }
                    .frame(maxWidth: 860).padding(16).frame(maxWidth: .infinity)
                }.id(category)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: category) {
            notices.removeAll()
            cursor = nil
            error = nil
            selection = nil
        }
        .task(id: LoadID(category: category, refresh: refresh)) { await load(reset: true) }
        .onChange(of: composer.sent) { if category == .chat { Task { await load(reset: true) } } }
        .onDisappear { request = UUID() }
    }

    private func row(_ session: ChatSession) -> some View {
        let selected = selection?.id == session.id
        let read = (acknowledged[session.id] ?? 0) >= (session.last?.id ?? Int64.max)
        return Button { selection = session } label: {
            HStack(spacing: 10) {
                CreatorAvatar(url: session.author.avatar, size: 38)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(session.author.name).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 2)
                        if let last = session.last {
                            Text(last.date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow))).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    HStack {
                        Text(session.last?.text ?? "").font(.callout).lineLimit(1).foregroundStyle(Theme.textSecondary)
                        Spacer(minLength: 0)
                        UnreadBadge(count: read ? 0 : session.unread)
                    }
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Theme.accentBlue.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func footer(empty: Bool, more: Bool) -> some View {
        if loading {
            ProgressView().controlSize(.small).padding()
        } else if let error {
            VStack {
                Text(error).font(.callout).foregroundStyle(.secondary)
                Button("重试") { Task { await load(reset: retryFirst) } }
            }.padding()
        } else if more {
            Button("加载更多") { Task { await load(reset: false) } }.padding()
        } else if empty {
            Label("暂无\(category.title)", systemImage: "tray").foregroundStyle(.secondary).padding(.top, 48)
        }
    }

    private func load(reset: Bool) async {
        guard !Task.isCancelled, reset || !loading else { return }
        let token = UUID()
        request = token
        loading = true
        error = nil
        defer { if token == request { loading = false } }
        do {
            if category == .chat {
                let before = reset ? nil : offset
                let page = try await BiliClient.shared.chatSessions(before: before, account: account)
                guard token == request, !Task.isCancelled else { return }
                if reset { sessions = [] }
                var seen = Set(sessions.map(\.id))
                sessions += page.sessions.filter { seen.insert($0.id).inserted }
                offset = page.next == before ? nil : page.next
            } else {
                let after = reset ? nil : cursor
                let page = try await BiliClient.shared.notices(category, after: after, account: account)
                guard token == request, !Task.isCancelled else { return }
                if reset { notices = [] }
                var seen = Set(notices.map(\.id))
                notices += page.notices.filter { seen.insert($0.id).inserted }
                cursor = page.next == after ? nil : page.next
            }
            if reset { await overview.refreshUnread() }
        } catch {
            guard token == request, !Task.isCancelled else { return }
            retryFirst = reset
            self.error = error.localizedDescription
        }
    }
}

private struct NoticeCard: View {
    let notice: InboxNotice
    let category: InboxCategory
    @EnvironmentObject private var app: AppModel

    private var action: String {
        switch category {
        case .at: "提到了我"
        case .like: notice.count > 1 ? "等 \(notice.count) 人赞了我" : "赞了我"
        case .reply: "回复了我"
        case .system, .chat: ""
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if category == .system {
                Image(systemName: "bell.fill").font(.title3).foregroundStyle(Theme.accentBlue)
                    .frame(width: 40, height: 40).background(Theme.accentBlue.opacity(0.1), in: Circle())
            } else {
                CreatorLink(author: notice.author) { CreatorAvatar(url: notice.author.avatar, size: 40) }
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    if category == .system {
                        Text(notice.author.name).fontWeight(.semibold)
                    } else {
                        CreatorLink(author: notice.author) {
                            Text(notice.author.name).fontWeight(.semibold).foregroundStyle(Theme.accentBlue).lineLimit(1)
                        }
                        Text(action).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if notice.date.timeIntervalSince1970 > 0 {
                        Text(notice.date.formatted(date: .numeric, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !notice.text.isEmpty {
                    Text(notice.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                if !notice.quote.isEmpty && notice.quote != notice.text {
                    Text(notice.quote).lineLimit(3).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                        .padding(.leading, 10).overlay(alignment: .leading) { Capsule().fill(Theme.border).frame(width: 3) }
                }
                if let url = notice.link {
                    HStack {
                        if let bv = VideoLink.parse(url.absoluteString) {
                            Button { app.openVideo(bv) } label: {
                                Label(title, systemImage: "play.rectangle").lineLimit(2)
                            }
                            Spacer()
                            Link(destination: url) { Image(systemName: "arrow.up.right.square") }
                                .help("在 B 站查看原文").accessibilityLabel("在 B 站查看原文")
                        } else {
                            Link(destination: url) { Label(title, systemImage: "arrow.up.right.square").lineLimit(2) }
                        }
                    }.buttonStyle(.plain).foregroundStyle(Theme.accentBlue)
                } else if category != .system && !notice.source.isEmpty {
                    Text(notice.source).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusLarge).strokeBorder(Theme.border, lineWidth: 0.6))
    }

    private var title: String { notice.source.isEmpty ? "查看原文" : notice.source }
}
