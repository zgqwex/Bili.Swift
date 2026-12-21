import Combine
import Foundation

/// The all-posts timeline is independent of the video grid and its cursor.
@MainActor
public final class MomentTimeline: ObservableObject {
    @Published public private(set) var posts: [Moment] = []
    @Published private var portal: [MomentAuthor] = []
    @Published private var readThrough: [String: String] = [:]

    public var authors: [MomentAuthor] {
        portal.map { author in
            var row = author
            if readThrough[String(row.id)] != nil { row.hasUpdate = false }
            return row
        }
    }

    @Published public private(set) var selected: MomentAuthor?
    @Published public private(set) var hasMore = false
    @Published public private(set) var loading = false
    @Published public private(set) var error: String?
    @Published public private(set) var authorError: String?

    private let client: BiliClient
    private var request = UUID()
    private var portalRequest = UUID()
    private var offset: String?
    private var visited = Set<String>()
    private var page = 1
    private var failedRefresh = false

    private let defaults: UserDefaults?
    private var readKey: String?

    public init(client: BiliClient = .shared, defaults: UserDefaults? = nil) {
        self.client = client
        self.defaults = defaults
    }

    // The portal only supplies a Boolean. Keep the newest viewed dynamic ID per
    // uploader until the portal acknowledges it or the feed shows a newer ID.
    private func updateReadState(_ update: (inout [String: String]) -> Void) {
        guard let user = client.currentUser else { return }
        let key = "BiliSwift.moments.read.\(user.id)"
        var markers = readKey == key ? readThrough : (defaults?.dictionary(forKey: key) as? [String: String] ?? [:])
        let previous = markers
        update(&markers)
        readKey = key
        if markers != readThrough { readThrough = markers }
        if markers != previous { defaults?.set(markers, forKey: key) }
    }

    private func notePage(_ items: [Moment], refresh: Bool) {
        updateReadState { markers in
            if let author = selected {
                guard refresh, portal.contains(where: { $0.id == author.id && $0.hasUpdate }),
                      let newest = items.compactMap({ UInt64($0.id) }).max() else { return }
                markers[String(author.id)] = String(newest)
            } else {
                for post in items {
                    guard let mid = post.body.author?.id, let id = UInt64(post.id),
                          let read = markers[String(mid)].flatMap(UInt64.init), id > read else { continue }
                    markers.removeValue(forKey: String(mid))
                }
            }
        }
    }

    public func loadAuthors() async {
        let token = UUID()
        portalRequest = token
        do {
            let list = try await client.momentAuthors()
            guard token == portalRequest, !Task.isCancelled else { return }
            authorError = nil
            updateReadState { markers in
                for author in list where !author.hasUpdate {
                    markers.removeValue(forKey: String(author.id))
                }
            }
            portal = list
        } catch {
            guard token == portalRequest, !Task.isCancelled else { return }
            authorError = error.localizedDescription
        }
    }

    public func select(_ author: MomentAuthor?) async {
        guard author?.id != selected?.id else { return }
        selected = author
        posts = []
        page = 1
        offset = nil
        hasMore = false
        await load()
    }

    public func retry() async {
        guard !loading, error != nil else { return }
        await load(refresh: failedRefresh)
    }

    public func load(refresh: Bool = true) async {
        if !refresh && (loading || !hasMore) { return }
        let token = UUID()
        request = token
        loading = true
        error = nil
        defer { if token == request { loading = false } }
        let next = refresh ? 1 : page
        do {
            let result = try await client.followingPage(videoOnly: false, author: selected?.id,
                                                        page: next, offset: refresh ? nil : offset)
            guard token == request, !Task.isCancelled else { return }
            if refresh { visited.removeAll() }
            notePage(result.posts, refresh: refresh)
            var ids = Set(refresh ? [] : posts.map(\.id))
            let additions = result.posts.filter { ids.insert($0.id).inserted }
            posts = refresh ? additions : posts + additions
            page = next + 1
            offset = result.offset
            hasMore = result.hasMore && (offset.map { visited.insert($0).inserted } ?? false)
        } catch {
            guard token == request, !Task.isCancelled else { return }
            failedRefresh = refresh
            self.error = error.localizedDescription
        }
    }
}
