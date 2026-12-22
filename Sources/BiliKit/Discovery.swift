import Foundation

public enum SearchOrder: String, CaseIterable, Sendable {
    case relevance = "totalrank", plays = "click", newest = "pubdate"
    case danmaku = "dm", favorites = "stow", replies = "scores"
}

public enum VideoFeed: Hashable, Sendable {
    case recommended, popular, classics, following
    case channel(Int, Int, SearchOrder)
    case ranking(region: Int)
    case search(String, SearchOrder)
}

public struct VideoResults: Sendable {
    public let cards: [VideoCard]
    public let hasMore: Bool
    public let offset: String?

    init(_ cards: [VideoCard], more: Bool = false, offset: String? = nil) {
        self.cards = cards
        self.hasMore = more
        self.offset = offset
    }
}

public enum VideoLink {
    /// Only interpret complete IDs and Bilibili video links. Ordinary keywords stay searchable.
    public static func parse(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var id = text
        if let url = URL(string: text), let host = url.host?.lowercased(),
           ["www.bilibili.com", "m.bilibili.com", "bilibili.com"].contains(host),
           ["http", "https"].contains(url.scheme?.lowercased()),
           url.pathComponents.count >= 3, url.pathComponents[1] == "video" {
            id = url.pathComponents[2]
        }
        guard id.range(of: #"^[Bb][Vv][0-9A-Za-z]{10}$"#, options: .regularExpression) != nil else { return nil }
        return "BV" + id.dropFirst(2)
    }

    public static func url(for id: String) -> URL {
        URL(string: "https://www.bilibili.com/video/")!.appendingPathComponent(id)
    }
}

extension BiliClient {
    /// Each view owns its cursor. A cancelled page cannot advance a different feed.
    public func videos(in feed: VideoFeed, page: Int = 1, offset: String? = nil) async throws -> VideoResults {
        let page = max(1, page)
        if feed != .following { await api.ensureBuvid() }
        try Task.checkCancellation()
        let response: FeedDTO
        var paged = true
        switch feed {
        case .recommended:
            response = try await api.getJSON(FeedDTO.self, path: "/x/web-interface/wbi/index/top/feed/rcmd",
                params: ["ps": "12", "fresh_idx": String(page), "feed_version": "V3",
                         "fresh_type": page == 1 ? "4" : "1", "homepage_ver": "1",
                         "plat": "1", "web_location": "333.1365"], wbi: true)
        case .popular:
            response = try await api.getJSON(FeedDTO.self, path: "/x/web-interface/popular",
                params: ["ps": "20", "pn": String(page)])
        case .classics:
            paged = false
            response = try await api.getJSON(FeedDTO.self, path: "/x/web-interface/popular/precious",
                params: ["page_size": "20", "page": String(page)])
        case .ranking(let region):
            response = try await api.getJSON(FeedDTO.self, path: "/x/web-interface/ranking/v2",
                params: ["rid": String(region), "type": "all", "web_location": "333.934"], wbi: true)
            paged = false
        case let .channel(id, topic, order):
            guard let channel = VideoChannel.all.first(where: { $0.id == id }) else { return VideoResults([]) }
            if topic == 0 && order == .relevance {
                struct RegionPage: Decodable { let archives: [FeedItemDTO] }
                let data = try await api.getJSON(RegionPage.self, path: "/x/web-interface/region/feed/rcmd",
                    params: ["from_region": String(id), "display_id": String(page), "request_cnt": "20",
                             "device": "web", "plat": "30"], wbi: true, referer: "https://www.bilibili.com/c/\(channel.route)/")
                let cards = data.archives.map(\.card).filter { !$0.id.isEmpty }
                return VideoResults(cards, more: !cards.isEmpty)
            }
            let keyword = channel.children.first(where: { $0.id == topic })?.name ?? channel.name
            let result = try await api.getJSON(SearchDTO.self, path: "/x/web-interface/wbi/search/type",
                params: ["keyword": keyword, "page": String(page), "search_type": "video", "order": order.rawValue,
                         "tids": String(channel.searchID)], wbi: true, referer: "https://search.bilibili.com/")
            return VideoResults(result.cards, more: page < result.pages)
        case let .search(keyword, order):
            let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return VideoResults([]) }
            let result = try await api.getJSON(SearchDTO.self, path: "/x/web-interface/wbi/search/type",
                params: ["keyword": q, "page": String(page), "search_type": "video", "order": order.rawValue],
                wbi: true, referer: "https://search.bilibili.com/")
            return VideoResults(result.cards, more: page < result.pages)
        case .following:
            let result = try await followingPage(videoOnly: true, page: page, offset: offset)
            return VideoResults(result.cards, more: result.hasMore && result.offset != offset && result.offset != nil, offset: result.offset)
        }
        let cards = response.items.filter { !$0.bvid.isEmpty }.map(\.card)
        return VideoResults(cards, more: paged && response.hasMore && !cards.isEmpty)
    }
}

struct SearchDTO: Decodable {
    let pages: Int
    let cards: [VideoCard]
    enum Keys: CodingKey { case numPages, result, v_voucher }
    enum Hit: String, CodingKey {
        case mid, aid, bvid, title, pic, author, upic, play, duration, pubdate
        case danmaku = "video_review"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        guard c.flexString(forKey: .v_voucher).isEmpty else {
            throw BiliError.decode("B 站暂时限制搜索，请稍后重试")
        }
        pages = c.flexInt(forKey: .numPages)
        guard c.contains(.result), try !c.decodeNil(forKey: .result) else {
            cards = []
            return
        }
        var results = try c.nestedUnkeyedContainer(forKey: .result)
        var list = [VideoCard]()
        while !results.isAtEnd {
            let h = try results.nestedContainer(keyedBy: Hit.self)
            let id = h.flexString(forKey: .bvid)
            guard !id.isEmpty else { continue }
            let title = h.flexString(forKey: .title)
                .replacingOccurrences(of: #"</?em\b[^>]*>"#, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
            list.append(VideoCard(id: id, title: title, coverURL: httpsURL(h.flexString(forKey: .pic)),
                authorName: h.flexString(forKey: .author), authorAvatarURL: httpsURL(h.flexString(forKey: .upic)),
                durationText: TextFormat.durationText(seconds: h.flexInt(forKey: .duration), raw: h.flexString(forKey: .duration)),
                playCountText: TextFormat.count(h.flexInt64(forKey: .play)),
                danmakuCountText: TextFormat.count(h.flexInt64(forKey: .danmaku)),
                publishText: TextFormat.relativeTime(h.flexInt64(forKey: .pubdate)), aid: h.flexInt64(forKey: .aid), authorMid: h.flexInt64(forKey: .mid)))
        }
        cards = list
    }
}
