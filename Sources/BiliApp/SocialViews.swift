import BiliKit
import SwiftUI

struct CreatorLink<Label: View>: View {
    let author: MomentAuthor
    @ViewBuilder var label: () -> Label
    @State private var showing = false

    var body: some View {
        if let url = CreatorProfile.url(for: author.id) {
            Button { showing = true } label: { label().contentShape(Rectangle()) }
                .buttonStyle(.plain).help("查看 \(author.name) 的主页")
                .sheet(isPresented: $showing) { CreatorView(creator: author, url: url) }
        } else { label() }
    }
}

struct FollowButton: View {
    let mid: Int64
    var initial: Bool? = nil
    @EnvironmentObject private var app: AppModel
    @State private var following: Bool?
    @State private var busy = false
    @State private var error: String?
    @State private var confirm = false

    var body: some View {
        if mid > 0 && app.user?.id != mid {
            Button {
                guard app.isLoggedIn else { app.showLoginSheet = true; return }
                if following == true { confirm = true } else { Task { await update(following == nil ? nil : true) } }
            } label: {
                Text(following == true ? "已关注" : (following == nil && app.isLoggedIn ? (error == nil ? "查询中…" : "重试关注状态") : "＋ 关注"))
            }
            .buttonStyle(.bordered).disabled(busy)
            .confirmationDialog("取消关注这位 UP 主？", isPresented: $confirm, titleVisibility: .visible) {
                Button("取消关注", role: .destructive) { Task { await update(false) } }
                Button("返回", role: .cancel) {}
            }
            .task(id: mid) {
                if let initial { following = initial }
                else if app.isLoggedIn { await update(nil) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .followDidChange)) { note in
                if note.object as? Int64 == mid { following = note.userInfo?["following"] as? Bool }
            }
            .help(error ?? (following == true ? "取消关注" : "关注 UP 主"))
            .alert("关注操作失败", isPresented: Binding(get: { following != nil && error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") {}
            } message: { Text(error ?? "") }
        }
    }

    private func update(_ value: Bool?) async {
        guard let account = app.user?.id, !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            if let value {
                try await BiliClient.shared.follow(mid, enabled: value, account: account)
                guard account == app.user?.id else { return }
                following = value
                NotificationCenter.default.post(name: .followDidChange, object: mid, userInfo: ["following": value])
            } else {
                following = try await BiliClient.shared.isFollowing(mid)
            }
        } catch { self.error = error.localizedDescription }
    }
}

private extension Notification.Name {
    static let followDidChange = Notification.Name("BiliSwift.followDidChange")
}

struct ContactsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppModel
    @State var fans: Bool
    @State private var groups: [FollowGroup] = []
    @State private var group: Int?
    @State private var groupError: String?

    var body: some View {
        VStack {
            HStack {
                Picker("列表", selection: $fans) {
                    Text("我的关注").tag(false)
                    Text("我的粉丝").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 200)
                if !fans {
                    Picker("分组", selection: $group) {
                        Text("全部分组").tag(Int?.none)
                        ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                    }.frame(maxWidth: 200)
                }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if !fans, let groupError { Text(groupError).font(.caption) }
            Divider()
            ContactRows(fans: fans, group: fans ? nil : group).id("\(fans)-\(group ?? Int.min)")
        }.padding().frame(width: 610, height: 510)
        .onChange(of: app.playingID) { dismiss() }
        .task {
            do { groups = try await BiliClient.shared.followGroups() }
            catch { groupError = "分组暂不可用，\(error.localizedDescription)" }
        }
    }
}

private struct ContactRows: View {
    let fans: Bool
    let group: Int?
    @State private var users: [MomentAuthor] = []
    @State private var page = 1
    @State private var more = true
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(users) { user in
                    HStack {
                        CreatorLink(author: user) {
                            HStack {
                                CreatorAvatar(url: user.avatar, size: 40)
                                Text(user.name).font(.headline)
                            }
                        }
                        Spacer()
                        FollowButton(mid: user.id, initial: fans ? nil : true)
                    }
                }
                if let error { Text(error) }
                if loading { ProgressView() }
                else if more { Button(error == nil ? "加载更多" : "重试") { Task { await load() } } }
                else if users.isEmpty { Text("暂无用户") }
            }.padding()
        }.task { await load() }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let data = try await BiliClient.shared.contacts(fans: fans, group: group, page: page)
            var seen = Set(users.map(\.id))
            let fresh = data.users.filter { $0.id > 0 && seen.insert($0.id).inserted }
            users += fresh
            more = data.more && !fresh.isEmpty
            page += 1
        } catch { self.error = error.localizedDescription }
    }
}
