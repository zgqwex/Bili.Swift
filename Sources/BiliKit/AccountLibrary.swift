import Combine
import Foundation

/// A session-scoped view of the signed-in account. Never merge the v1 Mac collections.
@MainActor
public final class AccountLibrary: ObservableObject {
    public struct Selection: Sendable {
        let account: Int64
        let aid: Int64
        let card: VideoCard
        public let folders: [FavoriteFolder]
        public var original: Set<Int64> { Set(folders.filter(\.containsVideo).map(\.mediaID)) }
    }

    @Published public private(set) var folders: [FavoriteFolder] = []
    @Published public private(set) var selected: FavoriteFolder?
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var folderWarning: String?
    @Published public private(set) var hasMore = false
    @Published public private(set) var needsLogin = false
    @Published public private(set) var pending = Set<String>()
    @Published private var videos: [VideoCard] = []
    @Published private var later = Set<String>()
    @Published private var favorites = Set<String>()
    @Published private var records: [String: WatchRecord] = [:]

    private let account: Int64?
    private let client: BiliClient
    private let guest: LocalLibrary?
    private var current: Shelf?
    private var page = 0
    private var cursor: HistoryCursor?
    private var request = UUID()
    private var laterRequest = UUID()
    private var favoriteRequests: [String: UUID] = [:]

    public init(client: BiliClient = .shared, defaults: UserDefaults? = .standard) {
        self.client = client
        account = client.currentUser?.id
        guest = account == nil ? LocalLibrary(defaults: defaults) : nil
    }

    private var active: Bool { account != nil && client.currentUser?.id == account }

    public func cards(_ shelf: Shelf) -> [VideoCard] {
        current == shelf ? videos : []
    }

    public func contains(_ id: String, in shelf: Shelf) -> Bool {
        switch shelf {
        case .favorites: favorites.contains(id)
        case .later: later.contains(id)
        case .history: records[id] != nil
        }
    }

    public func record(for id: String) -> WatchRecord? { records[id] ?? guest?.record(for: id) }

    public func load(_ shelf: Shelf, refresh: Bool = true, folder: FavoriteFolder? = nil) async {
        guard active else { return }
        guard refresh || (shelf == current && hasMore && !isLoading) else { return }
        let token = UUID()
        request = token
        if shelf != current || (folder != nil && folder?.id != selected?.id) {
            videos = []
            hasMore = false
            current = shelf
            if let folder { selected = folder }
        }
        isLoading = true
        errorMessage = nil
        needsLogin = false
        defer { if request == token { isLoading = false } }
        func valid() -> Bool { token == request && active && !Task.isCancelled }
        let nextPage = refresh ? 1 : page + 1
        let previous = refresh ? nil : cursor
        do {
            let incoming: [VideoCard]
            let more: Bool
            switch shelf {
            case .favorites:
                if refresh && folder == nil {
                    let mine = try await client.createdFolders()
                    guard valid() else { return }
                    var collected: [FavoriteFolder] = []
                    var warning: String?
                    do { collected = try await client.collectedFolders() }
                    catch { warning = "收藏的合集和收藏夹加载失败，请刷新重试" }
                    guard valid() else { return }
                    folderWarning = warning
                    folders = mine + collected
                    let choice = folders.first { $0.id == selected?.id } ?? folders.first
                    if choice?.id != selected?.id { videos = []; hasMore = false }
                    selected = choice
                }
                guard let selected else { videos = []; hasMore = false; return }
                let result = try await client.favorites(in: selected, page: nextPage)
                guard valid() else { return }
                incoming = result.cards
                more = result.hasMore
                if selected.kind == .created { favorites.formUnion(incoming.map(\.id)) }
            case .later:
                laterRequest = token
                let result = try await client.watchLater()
                guard valid(), laterRequest == token else { return }
                incoming = result
                more = false
                later = Set(incoming.map(\.id))
            case .history:
                let result = try await client.history(after: previous)
                guard valid() else { return }
                cursor = result.next
                more = cursor != nil && cursor != previous
                incoming = result.records.map(\.card)
                var known = refresh ? Set<String>() : Set(videos.map(\.id))
                var updated = refresh ? [:] : records
                for record in result.records where known.insert(record.card.id).inserted {
                    updated[record.card.id] = record
                }
                records = updated
            }
            var seen = refresh ? Set<String>() : Set(videos.map(\.id))
            let unique = incoming.filter { seen.insert($0.id).inserted }
            videos = refresh ? unique : videos + unique
            page = nextPage
            hasMore = more
        } catch {
            guard valid() else { return }
            if case BiliError.api(-101, _) = error { needsLogin = true }
            errorMessage = needsLogin ? "登录已过期，请重新登录" : error.localizedDescription
        }
    }

    /// Fetch membership once for all feed cards. No per-card network traffic on scroll.
    public func preloadLater() async {
        guard active, current != .later else { return }
        let token = UUID()
        laterRequest = token
        guard let result = try? await client.watchLater(), token == laterRequest, active else { return }
        later = Set(result.map(\.id))
    }

    private func resolve(_ card: VideoCard) async throws -> Int64 {
        guard card.episodeURL == nil else { throw BiliError.decode("番剧请在 B 站管理") }
        if let aid = card.aid { return aid }
        let detail = try await client.videoDetail(bvid: card.id)
        guard detail.aid > 0 else { throw BiliError.decode("无法获取视频编号") }
        return detail.aid
    }

    public func selection(for card: VideoCard) async throws -> Selection {
        guard let account, active else { throw BiliError.notLoggedIn }
        let token = UUID()
        favoriteRequests[card.id] = token
        defer { if favoriteRequests[card.id] == token { favoriteRequests[card.id] = nil } }
        let aid = try await resolve(card)
        guard active else { throw BiliError.expired }
        let choices = try await client.createdFolders(aid: aid)
        guard active, favoriteRequests[card.id] == token else { throw CancellationError() }
        let selection = Selection(account: account, aid: aid, card: card, folders: choices)
        if selection.original.isEmpty { favorites.remove(card.id) } else { favorites.insert(card.id) }
        return selection
    }

    public func save(_ selection: Selection, in ids: Set<Int64>) async throws {
        guard active, account == selection.account else { throw BiliError.expired }
        let card = selection.card
        guard ids.isSubset(of: selection.folders.map(\.mediaID)) else { throw BiliError.decode("收藏夹已变更") }
        guard !pending.contains(card.id) else { throw BiliError.network("请等待上一次操作完成") }
        let added = ids.subtracting(selection.original)
        let removed = selection.original.subtracting(ids)
        guard !added.isEmpty || !removed.isEmpty else { return }
        pending.insert(card.id)
        defer { pending.remove(card.id) }
        try await client.changeFavorites(aid: selection.aid, add: added, remove: removed, account: selection.account)
        guard active else { return }
        favoriteRequests[card.id] = nil
        if ids.isEmpty { favorites.remove(card.id) } else { favorites.insert(card.id) }
        guard current == .favorites else { return }
        if isLoading { await load(.favorites); return }
        folders = folders.map { folder in
            guard folder.kind == .created else { return folder }
            let delta = added.contains(folder.mediaID) ? 1 : removed.contains(folder.mediaID) ? -1 : 0
            return FavoriteFolder(mediaID: folder.mediaID, title: folder.title, count: max(0, folder.count + delta),
                                  kind: folder.kind, containsVideo: false)
        }
        guard let folder = folders.first(where: { $0.id == selected?.id }), folder.kind == .created else { return }
        selected = folder
        if removed.contains(folder.mediaID) { videos.removeAll { $0.id == card.id } }
        if added.contains(folder.mediaID), !videos.contains(where: { $0.id == card.id }) { videos.insert(card, at: 0) }
    }

    public func setLater(_ card: VideoCard, add: Bool) async throws {
        guard let account, active else { throw BiliError.notLoggedIn }
        guard pending.insert(card.id).inserted else { return }
        defer { pending.remove(card.id) }
        let aid = try await resolve(card)
        try await client.changeWatchLater(aid: aid, add: add, account: account)
        guard active else { return }
        laterRequest = UUID()
        if add { later.insert(card.id) } else { later.remove(card.id) }
        guard current == .later else { return }
        if isLoading { await load(.later); return }
        videos.removeAll { $0.id == card.id }
        if add { videos.insert(card, at: 0) }
    }

    public func removeHistory(_ card: VideoCard) async throws {
        guard let account, active else { throw BiliError.notLoggedIn }
        guard pending.insert(card.id).inserted else { return }
        defer { pending.remove(card.id) }
        let aid = try await resolve(card)
        try await client.deleteHistory(aid: aid, account: account)
        guard active else { return }
        records[card.id] = nil
        if current == .history {
            if isLoading { await load(.history) }
            else { videos.removeAll { $0.id == card.id } }
        }
    }

    public func resume(_ detail: VideoDetail) async -> WatchRecord? {
        guard active else { return guest?.record(for: detail.bvid) }
        if current == .history, videos.contains(where: { $0.id == detail.bvid }), let record = records[detail.bvid] {
            return record
        }
        do {
            let saved = try await client.lastPlayed(detail)
            guard active else { return nil }
            records[detail.bvid] = saved
            return saved
        } catch {
            return records[detail.bvid]
        }
    }

    public func remember(_ card: VideoCard, page: VideoPage, seconds: Int, duration: Int) {
        guest?.remember(card, page: page, seconds: seconds, duration: duration)
        records[card.id] = WatchRecord(card: card, cid: page.id, part: page.index, seconds: seconds,
                                       duration: duration, date: Date())
    }
}
