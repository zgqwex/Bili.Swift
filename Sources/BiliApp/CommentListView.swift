import BiliKit
import SwiftUI

struct DiscussionView: View {
    let target: CommentTarget
    var root: Comment?
    var inSheet = false
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var comments: [Comment] = []
    @State private var thread: Comment?
    @State private var replyTo: Comment?
    @State private var text = ""
    @State private var byHot = !UserDefaults.standard.bool(forKey: Preferences.newestComments)
    @State private var loading = false
    @State private var sending = false
    @State private var page = 1
    @State private var more = true
    @State private var error: String?
    @State private var actionError: String?
    @State private var likes: [Int64: Bool] = [:]
    var rootLike: Binding<Bool?>? = nil
    @State private var pending = Set<Int64>()
    @FocusState private var focus: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(root == nil ? "评论" : "全部回复").font(.headline)
                Spacer()
                if root == nil {
                    Button(byHot ? "按热度" : "按时间") {
                        byHot.toggle()
                        Task { await load(reset: true) }
                    }.disabled(loading)
                }
                Button { Task { await load(reset: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(loading)
                if inSheet { Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let root { row(root); Divider() }
                    ForEach(comments) { item in row(item); Divider() }
                    if let error { Text(error).foregroundStyle(.secondary) }
                    if loading { ProgressView().controlSize(.small) }
                    else if more || error != nil {
                        Button(error == nil ? "加载更多" : "重试") { Task { await load() } }
                    } else if comments.isEmpty { Text("暂无评论").foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            if let replyTo {
                HStack {
                    Text("回复 @\(replyTo.user.name)").lineLimit(1)
                    Spacer()
                    Button("取消") { self.replyTo = nil }
                }
            }
            HStack(alignment: .bottom) {
                TextField(root == nil ? "发表评论…" : "回复楼主…", text: $text, axis: .vertical)
                    .lineLimit(1...5).focused($focus).disabled(sending)
                    .background { if focus { EditingBoundary { focus = false } } }
                Button(sending ? "发送中" : "发送") { send() }
                    .disabled(sending || loading || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .onChange(of: focus) { app.composing = focus }
        .onDisappear { if focus { app.composing = false } }
        .task { if comments.isEmpty { await load(reset: true) } }
        .onChange(of: app.playingID) { if inSheet { dismiss() } }
        .sheet(item: $thread) { comment in
            DiscussionView(target: target, root: comment, inSheet: true, rootLike: $likes[comment.id])
                .frame(width: 520, height: 500)
        }
        .alert("评论操作失败", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("好") {}
        } message: { Text(actionError ?? "") }
    }

    private func row(_ item: Comment) -> some View {
        let user = MomentAuthor(id: item.user.mid, name: item.user.name, avatar: item.user.avatarURL)
        let active = (item.id == root?.id ? rootLike?.wrappedValue : likes[item.id]) ?? item.liked
        let count = max(0, item.likeCount + (active == item.liked ? 0 : (active ? 1 : -1)))
        return HStack(alignment: .top, spacing: 9) {
            CreatorLink(author: user) { CreatorAvatar(url: user.avatar, size: 32) }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CreatorLink(author: user) { Text(user.name).foregroundStyle(Theme.accentBlue).lineLimit(1) }
                    if let location = item.location { Text(location).lineLimit(1) }
                    Spacer(minLength: 0)
                    Text(item.publishTimeText)
                }.font(.caption).foregroundStyle(.secondary)
                Text(item.content).font(Theme.body(12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 15) {
                    Button { like(item, !active) } label: {
                        Label(TextFormat.count(Int64(count)), systemImage: active ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .foregroundStyle(active ? Theme.accentBlue : Theme.textSecondary)
                    }.disabled(pending.contains(item.id))
                    Button("回复") { replyTo = item; focus = true }.disabled(sending)
                    if root == nil && item.replyCount > 0 {
                        Button { thread = item } label: {
                            HStack(spacing: 3) {
                                Text("\(item.replyCount) 条回复")
                                Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                            }
                            .fontWeight(.medium)
                            .foregroundStyle(Theme.accentBlue)
                            .contentShape(Rectangle())
                        }
                        .help("查看楼中楼回复")
                        .accessibilityLabel("查看 \(item.replyCount) 条回复")
                    }
                }.font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 4)
    }

    private func load(reset: Bool = false) async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        if reset { page = 1; comments = []; more = true }
        do {
            let result = try await BiliClient.shared.comments(oid: target.oid, page: page, byHot: byHot,
                                                              type: target.type, root: root?.id)
            var seen = Set(comments.map(\.id))
            let fresh = result.comments.filter { seen.insert($0.id).inserted && $0.id != root?.id }
            comments += fresh
            page += 1
            more = result.hasNext && !fresh.isEmpty
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func account() -> Int64? {
        if let id = app.user?.id { return id }
        if inSheet { actionError = "请先登录 B 站账号" } else { app.showLoginSheet = true }
        return nil
    }

    private func like(_ comment: Comment, _ value: Bool) {
        guard let id = account(), pending.insert(comment.id).inserted else { return }
        Task {
            defer { pending.remove(comment.id) }
            do {
                try await BiliClient.shared.likeComment(comment.id, target: target, like: value, account: id)
                if comment.id == root?.id { rootLike?.wrappedValue = value }
                else { likes[comment.id] = value }
            } catch { actionError = error.localizedDescription }
        }
    }

    private func send() {
        guard !sending, let id = account() else { return }
        sending = true
        let parent = replyTo ?? root
        Task {
            defer { sending = false }
            do {
                try await BiliClient.shared.postComment(text, target: target, root: root?.id ?? parent?.id,
                                                        parent: parent?.id, account: id)
                text = ""
                replyTo = nil
                if root == nil && parent == nil { byHot = false }
                await load(reset: true)
            } catch { actionError = error.localizedDescription }
        }
    }
}
