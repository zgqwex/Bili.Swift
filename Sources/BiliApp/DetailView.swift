import BiliDanmaku
import BiliKit
import BiliPlayer
import SwiftUI

/// 播放器下方显示作者、统计和简介，侧栏提供分集、列表、评论和 AI 助手。
struct DetailView: View {
    let bvid: String
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: AccountLibrary
    @State private var hideInspector = false
    @StateObject private var model: DetailModel
    @StateObject private var assistant = VideoAssistant()
    @StateObject private var snapshot = FrameCapture()
    @StateObject private var reactions = VideoReactions()
    @State private var confirmTriple = false
    @State private var confirmCoins = false
    @State private var showCreator = false
    @State private var sidebarTab: SidebarTab = .episodes

    enum SidebarTab: String, CaseIterable {
        case episodes = "分集"
        case queue = "列表"
        case comments = "评论"
        case assistant = "AI 助手"
    }

    init(bvid: String, app: AppModel) {
        self.bvid = bvid
        _hideInspector = State(initialValue: UserDefaults.standard.bool(forKey: Preferences.hideInspector))
        _model = StateObject(wrappedValue: DetailModel(bvid: bvid, app: app))
    }

    var body: some View {
        GeometryReader { proxy in
            layout(size: proxy.size)
        }
        .background(Theme.windowBackground)
        .focusedSceneValue(\.captureFrame, snapshot.saving || app.showSettings ? nil : { snapshot.take(model) })
        .alert("截图失败", isPresented: Binding(get: { snapshot.error != nil },
                                               set: { if !$0 { snapshot.error = nil } })) {
            Button("好") {}
        } message: { Text(snapshot.error ?? "") }
        .sheet(isPresented: $showCreator) {
            if let detail = model.detail, let url = CreatorProfile.url(for: detail.authorMid) {
                CreatorView(creator: MomentAuthor(id: detail.authorMid, name: detail.authorName, avatar: detail.authorAvatarURL), url: url)
            }
        }
        .task { await model.load() }
        .task(id: model.detail?.aid) {
            if let detail = model.detail { await reactions.load(detail) }
        }
        .task(id: model.detail?.aid) {
            if app.isLoggedIn, let card = model.detail?.card {
                _ = try? await library.selection(for: card)
            }
        }
        .task { await model.loadRelated() }
        .onDisappear { assistant.reset(); model.teardown() }
        .onChange(of: model.currentCID) { assistant.reset() }
        .onChange(of: assistant.chapters) {
            model.useAssistantChapters(assistant.chapters, cid: assistant.chapterCID)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.teardown()
        }
        .onChange(of: model.detail?.bvid) { _, _ in
            sidebarTab = model.queue != nil ? .queue : (model.detail?.pages.count ?? 0) > 1 ? .episodes : .comments
        }
    }

    private func layout(size: CGSize) -> some View {
        HStack(spacing: 0) {
            // 左：播放器 + 信息
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !app.videoFullScreen {
                        // 标题条
                        HStack {
                            if model.privatePlay {
                                Label("无痕", systemImage: "eye.slash").foregroundStyle(.secondary)
                                    .help("本次不保存播放进度，也不向 B 站上报观看进度")
                            }
                            Text(model.detail?.title ?? "加载中…")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            VideoActions(model: model, snapshot: snapshot)
                            ShareLink(item: VideoLink.url(for: bvid)) {
                                Image(systemName: "square.and.arrow.up")
                            }.help("共享视频")
                            Button { hideInspector.toggle() } label: {
                                Image(systemName: "sidebar.right")
                            }.help(hideInspector ? "显示侧栏" : "隐藏侧栏")
                        }
                        .padding(.horizontal, 20)
                        .frame(height: 58)
                    }

                    // Keep this subtree in place so the NSView, audio and danmaku clock survive.
                    PlayerContainerView(model: model)
                        .aspectRatio(app.videoFullScreen ? size.width / max(1, size.height) : 16 / 9, contentMode: .fit)
                        .frame(width: app.videoFullScreen ? size.width : nil,
                               height: app.videoFullScreen ? size.height : nil)
                        .background(.black)

                    if !app.videoFullScreen {
                        if let detail = model.detail {
                            videoDetails(detail)
                        } else if let error = model.errorMessage {
                            Text(error)
                                .foregroundStyle(Theme.accentBlue)
                                .padding(20)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(app.videoFullScreen ? .hidden : .automatic)
            .scrollDisabled(app.videoFullScreen)

            if !hideInspector {
                if !app.videoFullScreen { Divider() }
                // Keep the selected tab and its scroll view alive while the video fills the window.
                sidebar.frame(minWidth: 300, idealWidth: 360, maxWidth: 390)
                    .frame(width: app.videoFullScreen ? 0 : nil)
                    .clipped()
                    .allowsHitTesting(!app.videoFullScreen)
                    .accessibilityHidden(app.videoFullScreen)
                    .disabled(app.videoFullScreen)
            }
        }
    }

    @ViewBuilder private func videoDetails(_ detail: VideoDetail) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                author(detail)
                Spacer(minLength: 0)
                statRow(detail)
                Spacer(minLength: 0)
                actions(detail)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    author(detail)
                    Spacer(minLength: 8)
                    actions(detail)
                }
                statRow(detail)
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) { author(detail) }
                statRow(detail)
                actions(detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .confirmationDialog("一键三连？", isPresented: $confirmTriple, titleVisibility: .visible) {
            Button("确认三连", role: .destructive) {
                Task {
                    await reactions.triple()
                    _ = try? await library.selection(for: detail.card)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("为《\(detail.title)》点赞、投币并收藏。最多扣除 \(reactions.remaining) 枚硬币，投出后无法撤回。")
        }
        .confirmationDialog("给 \(detail.authorName) 投币？", isPresented: $confirmCoins,
                            titleVisibility: .visible) {
            if reactions.remaining >= 1 {
                Button("投 1 枚硬币") { Task { await reactions.sendCoins(1) } }
            }
            if reactions.remaining >= 2 {
                Button("投 2 枚硬币") { Task { await reactions.sendCoins(2) } }
            }
            if !reactions.liked {
                ForEach(1..<(reactions.remaining + 1), id: \.self) { amount in
                    Button("投 \(amount) 枚并点赞") { Task { await reactions.sendCoins(amount, alsoLike: true) } }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("《\(detail.title)》\n将从当前 B 站账号扣除硬币，投出后无法撤回。")
        }
        .alert("未能确认操作结果", isPresented: Binding(
            get: { reactions.actionError != nil },
            set: { if !$0 { reactions.dismissError() } }
        )) { Button("好") {} } message: {
            Text(reactions.actionError ?? "")
        }

        let description = detail.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty && description != "-" {
            Text(description)
                .font(Theme.body(12))
                .foregroundStyle(Theme.textSecondary)
                .textSelection(.enabled)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
    }

    private func statRow(_ detail: VideoDetail) -> some View {
        HStack(spacing: 14) {
            stat("播放", "play.fill", detail.playCountText)
            stat("弹幕", "bubble.left.fill", detail.danmakuCountText)
            stat("点赞", "hand.thumbsup.fill", reactions.likeCount ?? detail.likeCountText)
            stat("投币", "centsign.circle", reactions.coinCount ?? detail.coinCountText)
            stat("收藏", "star.fill", detail.favoriteCountText)
        }
        .font(Theme.caption(11))
        .foregroundStyle(Theme.textSecondary)
        .fixedSize()
    }

    private func stat(_ title: String, _ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(text)")
        .help(title)
    }

    @ViewBuilder private func author(_ detail: VideoDetail) -> some View {
        if let url = CreatorProfile.url(for: detail.authorMid) {
            Button { showCreator = true } label: {
                authorLabel(detail).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("查看 \(detail.authorName) 的主页")
            .accessibilityLabel("查看 \(detail.authorName) 的主页")
            .contextMenu { Link("在浏览器中打开 UP 主主页", destination: url) }
            FollowButton(mid: detail.authorMid)
        } else {
            authorLabel(detail)
        }
    }

    private func authorLabel(_ detail: VideoDetail) -> some View {
        HStack(spacing: 12) {
            CreatorAvatar(url: detail.authorAvatarURL, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(detail.authorName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(detail.publishTimeText)
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func actions(_ detail: VideoDetail) -> some View {
        HStack(spacing: 8) {
            if let error = reactions.readError {
                actionButton("重载互动状态", icon: "arrow.clockwise") {
                    Task { await reactions.load(detail) }
                }.help(error)
            } else {
                let liked = reactions.liked
                let own = app.user?.id == detail.authorMid
                let full = app.isLoggedIn && reactions.ready && reactions.remaining == 0
                let likeHint = liked ? "取消点赞" : "点赞"
                Group {
                    actionButton(liked ? "已点赞" : "点赞", icon: liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                                 selected: liked) {
                        guard app.isLoggedIn else { app.showLoginSheet = true; return }
                        Task { await reactions.setLiked(!liked) }
                    }
                    .buttonStyle(LikeButtonStyle(triple: full ? nil : {
                        guard app.isLoggedIn else { app.showLoginSheet = true; return }
                        guard reactions.ready, !reactions.pending, reactions.remaining > 0 else { return }
                        confirmTriple = true
                    }))
                    .help(full ? likeHint : "点击\(likeHint)，长按一键三连")
                    actionButton(reactions.coins > 0 ? "已投 \(reactions.coins) 枚" : "投币",
                                 icon: "centsign.circle", selected: reactions.coins > 0) {
                        guard app.isLoggedIn else { app.showLoginSheet = true; return }
                        confirmCoins = true
                    }
                    .disabled(full).help(own ? "不能给自己的视频投币" : "选择投币数量")
                }.disabled(app.isLoggedIn && (!reactions.ready || reactions.pending))
            }
            saveButton(.favorites, card: detail.card)
            saveButton(.later, card: detail.card)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private func actionButton(_ title: String, icon: String, selected: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .lineLimit(1).minimumScaleFactor(0.8)
                .font(Theme.body(12))
                .foregroundStyle(selected ? Theme.accentBlue : Theme.textPrimary)
                .padding(.horizontal, 12).frame(height: 32)
                .chrome(16, selected: selected, interactive: true)
        }
    }

    private func saveButton(_ shelf: Shelf, card: VideoCard) -> some View {
        let saved = library.contains(card.id, in: shelf)
        let title = shelf == .favorites ? (saved ? "已收藏" : "收藏") : (saved ? "已加入稍后再看" : "稍后再看")
        return actionButton(title, icon: saved ? "checkmark" : shelf.icon, selected: saved) {
            app.edit(card, in: shelf)
        }
        .disabled(library.pending.contains(card.id))
        .help(shelf == .favorites ? "选择收藏夹" : (saved ? "移出稍后再看" : "加入稍后再看"))
    }

    // MARK: - 右侧栏

    private var sidebar: some View {
        VStack(spacing: 0) {
            // 标签栏
            HStack(spacing: 17) {
                ForEach(SidebarTab.allCases, id: \.self) { tab in
                    Button {
                        sidebarTab = tab
                    } label: {
                        VStack(spacing: 6) {
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: sidebarTab == tab ? .semibold : .regular))
                                .foregroundStyle(sidebarTab == tab ? Theme.textPrimary : Theme.textSecondary)
                            Capsule().fill(sidebarTab == tab ? Theme.accentBlue : .clear)
                                .frame(width: 22, height: 3)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .frame(height: 58)

            Divider()

            switch sidebarTab {
            case .episodes:
                episodesTab
            case .queue:
                QueuePanel(model: model)
            case .comments:
                commentsTab
            case .assistant:
                VideoAIPanel(assistant: assistant, model: model)
            }
        }
    }

    private var episodesTab: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if let detail = model.detail {
                    ForEach(detail.pages) { page in
                        episodeRow(page, cover: detail.coverURL)
                    }
                }
            }
            .padding(18)
        }
    }

    private func episodeRow(_ page: VideoPage, cover: URL?) -> some View {
        let isCurrent = page.id == model.currentCID
        return Button {
            Task { await model.selectPage(page) }
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    AsyncImage(url: cover) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Theme.cardBackground
                    }
                    .frame(width: 118, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall))

                    Text(TextFormat.durationText(seconds: page.durationSeconds))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 3))
                        .padding(4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("P\(page.index) \(page.title)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .padding(8)
            .background(isCurrent ? Theme.cardBackground : .clear, in: RoundedRectangle(cornerRadius: Theme.radiusMedium))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusMedium)
                    .stroke(isCurrent ? Theme.accentBlue : .clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var commentsTab: some View {
        if let detail = model.detail { DiscussionView(target: CommentTarget(detail.aid)) }
    }
}

/// A completed hold consumes the press. Releasing it must never toggle the like.
private struct LikeButtonStyle: PrimitiveButtonStyle {
    let triple: (() -> Void)?
    private let duration = 0.8
    @Environment(\.isEnabled) private var enabled
    @GestureState private var holding = false

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let button = configuration.label
            .contentShape(Capsule())
            .overlay {
                if triple != nil {
                    Capsule().inset(by: 1).trim(from: 0, to: holding ? 1 : 0)
                        .stroke(Theme.accentBlue, lineWidth: 2)
                        .animation(holding ? .linear(duration: duration) : nil, value: holding)
                        .allowsHitTesting(false)
                }
            }
            .gesture(
                LongPressGesture(minimumDuration: duration, maximumDistance: 12)
                    .updating($holding) { value, state, _ in state = value }
                    .simultaneously(with: TapGesture())
                    .onEnded { result in
                        guard enabled else { return }
                        if result.first == true {
                            triple?()
                        } else if result.second != nil {
                            configuration.trigger()
                        }
                    }
            )
            .accessibilityAction { configuration.trigger() }

        if let triple {
            button.accessibilityAction(named: "一键三连") { triple() }
        } else {
            button
        }
    }
}
