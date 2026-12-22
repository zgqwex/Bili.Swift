import BiliKit
import SwiftUI

struct AccountButton: View {
    let user: BiliUser
    let overview: AccountOverview
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL
    @State private var showing = false
    @State private var sheet: Panel?
    @State private var confirmLogout = false

    private enum Panel: String, Identifiable {
        case moments, following, fans
        var id: Self { self }
    }

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 5) {
                AccountAvatar(url: user.avatarURL)
                Image(systemName: "chevron.down").font(.caption2.bold()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("账号，\(user.name)")
        .help(user.name)
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            AccountPopover(user: user, overview: overview) { action in
                showing = false
                switch action {
                case .moments: sheet = .moments
                case .following: sheet = .following
                case .fans: sheet = .fans
                case .website:
                    if let url = CreatorProfile.url(for: user.id) { openURL(url) }
                case .shelf(let shelf): app.navigate(.account(shelf))
                case .logout: confirmLogout = true
                }
            }
        }
        .sheet(item: $sheet) { destination in
            switch destination {
            case .moments:
                if let url = CreatorProfile.url(for: user.id) {
                    CreatorView(creator: MomentAuthor(id: user.id, name: user.name, avatar: user.avatarURL),
                                url: url, ownSpace: true)
                }
            case .following, .fans:
                ContactsView(fans: destination == .fans)
            }
        }
        .alert("退出当前账号？", isPresented: $confirmLogout) {
            Button("取消", role: .cancel) {}
            Button("退出登录", role: .destructive) { app.logout() }
        } message: { Text("将清除这台 Mac 上的登录状态。") }
    }
}

private struct AccountPopover: View {
    enum Action { case moments, following, fans, website, shelf(Shelf), logout }

    let user: BiliUser
    @ObservedObject var overview: AccountOverview
    let select: (Action) -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("BiliSwift.classicAppearance") private var classic = false

    var body: some View {
        VStack(spacing: 0) {
            profile.padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 15)
            statistics.padding(.horizontal, 5).padding(.bottom, 8)
            if overview.countsUnavailable {
                Button { Task { await overview.refreshCounts() } } label: {
                    Label(overview.counts == nil ? "统计暂不可用，点击重试" : "统计刷新失败，点击重试",
                          systemImage: "arrow.clockwise")
                        .font(.caption).foregroundStyle(Theme.accentBlue)
                }.padding(.bottom, 6)
            }
            row("个人主页", icon: "person.crop.rectangle", action: .website)
            ForEach(Shelf.allCases) { shelf in
                row(shelf.rawValue, icon: shelf.icon, action: .shelf(shelf))
            }
            Divider().padding(.horizontal, 9).padding(.vertical, 6)
            row("退出登录", icon: "rectangle.portrait.and.arrow.right", action: .logout)
        }
        .buttonStyle(.plain)
        .padding(10)
        .frame(width: 300)
        // Keep small captions readable over both video and bright pages behind the glass.
        .background(Theme.cardBackground.opacity(reduceTransparency || classic ? 1 : 0.55))
        .task { await overview.refresh(includeCounts: true) }
    }

    private var profile: some View {
        HStack(spacing: 13) {
            AccountAvatar(url: user.avatarURL, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    if user.vipStatus {
                        Image(systemName: "crown.fill").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white).frame(width: 19, height: 19)
                            .background(Color(red: 0.92, green: 0.23, blue: 0.48), in: Circle())
                            .overlay(Circle().stroke(Theme.cardBackground, lineWidth: 1.5))
                            .offset(x: 2, y: 1).accessibilityLabel("大会员")
                    }
                }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(user.name).font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary).lineLimit(1).help(user.name)
                    Text("LV\(user.level)").font(.system(size: 10, weight: .heavy)).italic()
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .foregroundStyle(levelColor).background(levelColor.opacity(0.14), in: .rect(cornerRadius: 4))
                        .fixedSize().accessibilityLabel("等级 \(user.level)")
                }
                let signature = overview.bio.flatMap { $0.isEmpty ? nil : $0 } ?? "UID \(String(user.id))"
                Text(signature).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    .lineLimit(1).help(signature)
            }
            Spacer(minLength: 0)
        }
    }

    private var levelColor: Color {
        switch user.level {
        case 6...: Color.dynamic(light: 0xC03641, dark: 0xFF9398)
        case 4...5: Color.dynamic(light: 0xA64B00, dark: 0xFFB467)
        case 2...3: Color.dynamic(light: 0x00755F, dark: 0x6FDCB5)
        default: Theme.accentBlue
        }
    }

    private var statistics: some View {
        HStack(spacing: 0) {
            stat("动态", count: overview.counts?.moments, action: .moments)
            Divider().frame(height: 25)
            stat("关注", count: overview.counts?.following, action: .following)
            Divider().frame(height: 25)
            stat("粉丝", count: overview.counts?.fans, action: .fans)
        }
        .padding(3)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
    }

    private func stat(_ name: String, count: Int64?, action: Action) -> some View {
        let value = count.map(String.init) ?? "暂未获取"
        return Button { select(action) } label: {
            VStack(spacing: 4) {
                Text(count.map(TextFormat.count) ?? "—")
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.75)
                Text(name).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(AccountItemStyle())
        .help("我的\(name)  \(value)")
        .accessibilityLabel("我的\(name)").accessibilityValue(value)
    }

    private func row(_ title: String, icon: String, action: Action) -> some View {
        Button { select(action) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .frame(width: 20).accessibilityHidden(true)
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer()
                switch action {
                case .website:
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary).accessibilityLabel("浏览器打开")
                case .shelf(let shelf):
                    Text(shelf == .favorites ? "⌘2" : shelf == .later ? "⌘3" : "⌘4")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                default: EmptyView()
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12).frame(height: 35)
            .contentShape(Rectangle())
        }
        .buttonStyle(AccountItemStyle())
    }
}

private struct AccountItemStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Theme.accentBlue.opacity(configuration.isPressed ? 0.2 : hovered ? 0.11 : 0),
                        in: .rect(cornerRadius: 10))
            .onHover { hovered = $0 }
    }
}
