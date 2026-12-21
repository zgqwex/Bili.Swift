import BiliKit
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var library: AccountLibrary
    @StateObject private var model = FeedModel()
    @StateObject private var timeline = MomentTimeline(
        defaults: ProcessInfo.processInfo.environment["BILISWIFT_EPHEMERAL"] == "1" ? nil : .standard
    )
    @AppStorage(Preferences.videoMoments) private var videoMoments = true
    @AppStorage("BiliSwift.compactGrid") private var compact = false
    @AppStorage(Preferences.manualPaging) private var manualPaging = false
    let hideCategories: Bool

    var body: some View {
        HStack(spacing: 0) {
            if !hideCategories && app.section != .online(.following) {
                categories.frame(width: 224)
            }
            VStack(spacing: 0) {
                heading.frame(height: 58).padding(.horizontal, 20)
                Divider()
                switch app.section {
                case .account(let shelf):
                    account(shelf)
                        .task(id: shelf) { await library.load(shelf) }
                case .online(.following) where !app.isLoggedIn:
                    ContentUnavailableView {
                        Label("登录后查看关注动态", systemImage: "person.2")
                    } actions: {
                        Button("扫码登录") { app.showLoginSheet = true }
                    }
                case .online(.following) where !videoMoments:
                    MomentView(timeline: timeline)
                case .online(let feed):
                    online(feed)
                        .task(id: feed) { await model.open(feed) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .focusedSceneValue(\.refreshFeed, canRefresh ? refresh : nil)
    }

    private var canRefresh: Bool {
        guard !app.showSettings, app.playingID == nil else { return false }
        switch app.section {
        case .account: return app.isLoggedIn && !library.isLoading
        case .online(.following): return app.isLoggedIn && !(videoMoments ? model.isLoading : timeline.loading)
        case .online: return !model.isLoading
        }
    }

    private var refreshButton: some View {
        Button(action: refresh) { Label("刷新", systemImage: "arrow.clockwise") }
            .disabled(!canRefresh)
    }

    private func refresh() {
        guard canRefresh else { return }
        switch app.section {
        case .account(let shelf):
            Task { await library.load(shelf) }
        case .online(.following) where !videoMoments:
            Task {
                async let authors: Void = timeline.loadAuthors()
                await timeline.load()
                await authors
            }
        case .online(let feed):
            Task { await model.load(feed, refresh: true) }
        }
    }

    @ViewBuilder
    private func account(_ shelf: Shelf) -> some View {
        if !app.isLoggedIn || library.needsLogin {
            ContentUnavailableView {
                Label(library.needsLogin ? "登录已过期" : "登录后查看\(shelf.rawValue)", systemImage: shelf.icon)
            } actions: {
                Button("扫码登录") { app.showLoginSheet = true }
            }
        } else {
            let cards = library.cards(shelf)
            VStack(spacing: 0) {
                if let error = library.errorMessage {
                    HStack {
                        Label(error, systemImage: "exclamationmark.triangle").lineLimit(2)
                        Button("重试") { Task { await library.load(shelf) } }
                    }.padding()
                }
                if shelf == .favorites, let warning = library.folderWarning {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).padding(8)
                }
                if !cards.isEmpty {
                    grid(cards, feed: nil, shelf: shelf)
                        .id(shelf == .favorites ? library.selected?.id : nil)
                } else if library.isLoading {
                    ProgressView("正在读取 B 站数据…")
                } else if library.errorMessage == nil {
                    ContentUnavailableView {
                        Label(library.hasMore ? "本页没有可播放的视频" : "暂无可播放的视频", systemImage: shelf.icon)
                    } description: {
                        if shelf == .history { Text("这里显示 B 站账号的视频观看记录。") }
                        else if shelf == .favorites { Text("可以从左侧或顶部切换收藏夹。") }
                        else { Text("在视频卡片或播放页点“稍后再看”即可加入。") }
                    } actions: {
                        if library.hasMore {
                            Button("加载下一页") { Task { await library.load(shelf, refresh: false) } }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            switch app.section {
            case .online(.following):
                Label("关注动态", systemImage: "person.2").font(Theme.title(16))
                Spacer()
                if app.isLoggedIn {
                    if videoMoments { density }
                    refreshButton
                }
            case .online(let feed):
                Label(feed.label.title, systemImage: feed.label.icon)
                    .font(Theme.title(16)).lineLimit(1)
                if model.showingPopular && feed == .recommended {
                    Text("推荐暂不可用，显示热门").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if case let .search(term, sort) = feed {
                    Picker("排序", selection: Binding(get: { sort }, set: { app.navigate(.online(.search(term, $0))) })) {
                        Text("综合").tag(SearchOrder.relevance)
                        Text("最多播放").tag(SearchOrder.plays)
                        Text("最新").tag(SearchOrder.newest)
                    }
                    .labelsHidden().fixedSize()
                }
                density
                refreshButton
            case .account(let shelf):
                if shelf == .favorites, let folder = library.selected {
                    Menu {
                        ForEach(library.folders) { item in
                            Button {
                                Task { await library.load(.favorites, folder: item) }
                            } label: {
                                Label(item.title, systemImage: item.id == folder.id ? "checkmark" : "folder")
                            }
                        }
                    } label: {
                        Label(folder.title, systemImage: "folder").font(Theme.title(16)).lineLimit(1)
                    }
                    .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 260, alignment: .leading)
                } else {
                    Label(shelf.rawValue, systemImage: shelf.icon).font(Theme.title(16))
                }
                let count = library.cards(shelf).count
                if count > 0 {
                    Text(library.hasMore ? "已加载 \(count) 个视频" : shelf == .favorites ? "\(count) 个可播放视频" : "\(count) 个视频")
                        .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer()
                density
                if app.isLoggedIn {
                    refreshButton
                }
            }
        }
        .overlay {
            if app.section == .online(.following) {
                Picker("动态类型", selection: $videoMoments) {
                    Text("仅视频动态").tag(true)
                    Text("综合动态").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 218)
            }
        }
    }

    private var density: some View {
        Button { compact.toggle() } label: {
            Image(systemName: compact ? "square.grid.2x2" : "square.grid.3x3")
        }
        .help(compact ? "标准卡片" : "紧凑卡片")
    }

    @ViewBuilder
    private func online(_ feed: VideoFeed) -> some View {
        VStack(spacing: 0) {
            if let error = model.errorMessage {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").lineLimit(2)
                    Button("重试") { Task { await model.retry(feed) } }
                }
                .padding()
            }
            if !model.items.isEmpty {
                grid(model.items, feed: feed, shelf: nil)
            } else if model.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.errorMessage == nil {
                if model.hasMore {
                    Button("加载下一页") { Task { await model.load(feed, refresh: false) } }
                } else {
                    ContentUnavailableView("暂无视频", systemImage: feed.label.icon)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func grid(_ items: [VideoCard], feed: VideoFeed?, shelf: Shelf?) -> some View {
        let spacing: CGFloat = compact ? 12 : 18
        let columns = [GridItem(.adaptive(minimum: compact ? 188 : 244), spacing: spacing)]
        return ScrollView {
            LazyVGrid(columns: columns, spacing: spacing) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, card in
                    VideoCardView(card: card, rank: feed?.ranked == true ? index + 1 : nil, shelf: shelf)
                        .onAppear {
                            guard !manualPaging, !app.showSettings, app.playingID == nil, index == items.count - 1 else { return }
                            if let feed, model.errorMessage == nil {
                                Task { await model.load(feed, refresh: false) }
                            } else if let shelf, library.hasMore, library.errorMessage == nil {
                                Task { await library.load(shelf, refresh: false) }
                            }
                        }
                }
            }
            .padding(spacing)
            if let shelf, library.isLoading {
                ProgressView().controlSize(.small).padding(.bottom, 15).accessibilityLabel(shelf.rawValue)
            } else if let shelf, library.hasMore && library.errorMessage == nil {
                Button("加载更多") { Task { await library.load(shelf, refresh: false) } }.padding(.bottom)
            } else if let feed, model.isLoading {
                ProgressView().controlSize(.small).padding(.bottom, 15).accessibilityLabel(feed.label.title)
            } else if let feed, model.hasMore && model.errorMessage == nil {
                Button("加载更多") { Task { await model.load(feed, refresh: false) } }.padding(.bottom)
            }
        }
        .id(app.section)
    }

    @ViewBuilder
    private func folderGroup(_ title: String, folders: [FavoriteFolder]) -> some View {
        if !folders.isEmpty {
            Divider().padding(.vertical, 4)
            Text(title).font(Theme.caption()).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
            ForEach(folders) { folder in
                let selected = library.selected?.id == folder.id
                Button {
                    Task { await library.load(.favorites, folder: folder) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: folder.kind == .season ? "rectangle.stack" : selected ? "folder.fill" : "folder")
                            .frame(width: 19)
                        Text(folder.title).lineLimit(1)
                        Spacer(minLength: 0)
                        Text("\(folder.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12).frame(height: 34)
                    .foregroundStyle(selected ? Theme.accentBlue : Theme.textPrimary)
                    .background(selected ? Theme.accentBlue.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(folder.title)
            }
        }
    }

    private var categories: some View {
        VStack(spacing: 0) {
            HStack {
                if case .account = app.section {
                    Label("我的 B 站", systemImage: "person.crop.circle").font(Theme.title(14))
                    Spacer()
                } else {
                    Text("流行视频").font(Theme.title(15))
                    Spacer()
                    Button { app.navigate(.online(.classics)) } label: {
                        Label("精选推荐", systemImage: "play.square.stack").font(Theme.body(12))
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.accentBlue)
                }
            }
            .padding(.horizontal, 16).frame(height: 58)
            Divider()
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    if case .account = app.section {
                        ForEach(Shelf.allCases) { shelf in
                            CategoryRow(destination: .account(shelf), name: shelf.rawValue, icon: shelf.icon)
                        }
                        if app.section == .account(.favorites), app.isLoggedIn {
                            folderGroup("我创建的", folders: library.folders.filter { $0.kind == .created })
                            folderGroup("我收藏的", folders: library.folders.filter { $0.kind != .created })
                        }
                    } else {
                        ForEach([VideoFeed.recommended, .popular, .ranking(region: 0)], id: \.self) { feed in
                            CategoryRow(destination: .online(feed), name: feed.label.title, icon: feed.label.icon)
                        }
                        ForEach(Region.ranked) { region in
                            CategoryRow(destination: .online(.ranking(region: region.id)), name: region.name,
                                        icon: region.icon, tint: region.color, detail: "分区排行榜")
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 18)
            }
        }

    }
}

private struct CategoryRow: View {
    @EnvironmentObject private var app: AppModel
    let destination: SectionPage
    let name: String
    let icon: String
    var tint = Theme.textSecondary
    var detail = ""
    @State private var hover = false

    var body: some View {
        let active = app.section == destination
        Button { app.navigate(destination) } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 19).foregroundStyle(active ? Theme.accentBlue : tint)
                Text(name).font(.system(size: 14, weight: active ? .semibold : .regular))
                if !detail.isEmpty {
                    Text(detail).font(Theme.caption()).foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, 12).frame(height: 41)
            .background {
                if active { Color.clear.chrome(11, selected: true, interactive: true) }
                else if hover { RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.05)) }
            }
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(active ? Theme.accentBlue.opacity(0.85) : .clear, lineWidth: 1.3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
