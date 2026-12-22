import BiliKit
import SwiftUI

@MainActor
final class FeedModel: ObservableObject {
    @Published private(set) var items: [VideoCard] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasMore = false
    @Published private(set) var showingPopular = false
    private(set) var feed: VideoFeed?
    private(set) var batchID = UUID()
    private(set) var isRefreshing = false
    private var page = 1
    private var offset: String?
    private var seenOffsets = Set<String>()
    private var failedRefresh = false
    private var request = UUID()

    func open(_ source: VideoFeed) async {
        if source == .recommended, feed == source, isLoading || page > 1 || errorMessage != nil { return }
        if source == .following, feed == source, !items.isEmpty { return }
        await load(source, refresh: true)
    }

    func retry(_ source: VideoFeed) async {
        guard source == feed, errorMessage != nil, !isLoading else { return }
        await load(source, refresh: failedRefresh)
    }

    func load(_ source: VideoFeed, refresh: Bool) async {
        if !refresh && (source != feed || !hasMore || isLoading) { return }
        let token = UUID()
        request = token
        if source != feed {
            feed = source
            items = []
            page = 1
            offset = nil
            hasMore = false
            showingPopular = false
        }
        isRefreshing = refresh
        isLoading = true
        errorMessage = nil
        defer {
            if request == token {
                isRefreshing = false
                isLoading = false
            }
        }
        let next = refresh ? 1 : page
        do {
            var usePopular = !refresh && showingPopular
            let result: VideoResults
            do {
                result = try await BiliClient.shared.videos(in: usePopular ? .popular : source, page: next,
                                                           offset: refresh ? nil : offset)
            } catch {
                // Only fall back to popular on an empty home. A failed refresh keeps the current batch.
                guard source == .recommended, refresh, items.isEmpty, !Task.isCancelled, token == request else { throw error }
                usePopular = true
                result = try await BiliClient.shared.videos(in: .popular)
            }
            guard token == request, !Task.isCancelled else { return }
            var seen = Set(refresh ? [] : items.map(\.id))
            let fresh = result.cards.filter { seen.insert($0.id).inserted }
            if refresh && source == .recommended {
                guard !fresh.isEmpty || items.isEmpty else {
                    failedRefresh = true
                    errorMessage = "暂时没有新的推荐，已保留原列表。"
                    return
                }
                batchID = token
            }
            items = refresh ? fresh : items + fresh
            showingPopular = usePopular
            page = next + 1
            offset = result.offset
            if refresh { seenOffsets.removeAll() }
            if source == .following {
                hasMore = result.hasMore && (offset.map { seenOffsets.insert($0).inserted } ?? false)
            } else {
                hasMore = result.hasMore && !fresh.isEmpty
            }
        } catch {
            guard token == request, !Task.isCancelled else { return }
            failedRefresh = refresh
            errorMessage = error.localizedDescription
        }
    }
}

struct Region: Identifiable {
    let id: Int
    let name: String
    let icon: String
    let color: Color
    init(_ id: Int, _ name: String, _ icon: String, _ color: Color) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
    }

    // Bilibili web channel_list / popular_page_sort. The old partition IDs return archived charts.
    static let ranked = [
        Region(1005, "动画", "play.tv.fill", .indigo), Region(1003, "音乐", "headphones", .cyan),
        Region(1004, "舞蹈", "figure.dance", .pink), Region(1008, "游戏", "gamecontroller.fill", .green),
        Region(1010, "知识", "lightbulb.fill", .orange), Region(1012, "科技数码", "desktopcomputer", .blue),
        Region(1013, "汽车", "car.fill", .cyan), Region(1018, "体育运动", "figure.run", .mint),
        Region(1002, "娱乐", "sparkles.tv.fill", .purple), Region(1020, "美食", "fork.knife", .orange),
        Region(1024, "动物", "pawprint.fill", .pink), Region(1007, "鬼畜", "face.smiling", .red),
        Region(1014, "时尚美妆", "tshirt.fill", .pink), Region(1001, "影视", "film.fill", .indigo),
    ]
}

extension VideoFeed {
    var label: (title: String, icon: String) {
        switch self {
        case .recommended: ("推荐视频", "sparkles")
        case .popular: ("热门", "flame")
        case .channel: ("视频分区", "play.rectangle")
        case .classics: ("入站必刷", "play.rectangle")
        case .following: ("关注动态", "person.2")
        case .ranking(region: 0): ("全区排行榜", "trophy")
        case .ranking(let id): ((Region.ranked.first { $0.id == id }?.name ?? "") + "排行榜", "chart.bar")
        case .search(let term, _): ("“\(term)” 的搜索结果", "magnifyingglass")
        }
    }
    var ranked: Bool {
        if case .ranking = self { return true }
        return false
    }
}
