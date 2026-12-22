import Foundation

public enum SearchKind: String, CaseIterable, Sendable {
    case video, bili_user, media_bangumi, media_ft, live_room, article
    public var title: String {
        switch self {
        case .video: "视频"
        case .bili_user: "用户"
        case .media_bangumi: "番剧"
        case .media_ft: "影视"
        case .live_room: "直播"
        case .article: "专栏"
        }
    }
}

public struct SearchEntry: Identifiable, Sendable {
    public let id: Int64
    public let title: String
    public let subtitle: String
    public let image: URL?
    public let destination: URL
}

struct SearchPage: Decodable {
    let numPages: Int
    let result: [Hit]?
    private enum Key: CodingKey { case numPages, result, v_voucher }

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Key.self)
        guard data.flexString(forKey: .v_voucher).isEmpty else {
            throw BiliError.decode("B 站暂时限制搜索，请稍后重试")
        }
        numPages = data.flexInt(forKey: .numPages, default: 1)
        result = try data.decodeIfPresent([Hit].self, forKey: .result)
    }

    struct Hit: Decodable {
        enum Key: CodingKey {
            case mid, uname, upic, usign, fans, title, season_id, cover, styles, desc
            case id, author_name, image_urls, roomid, room_id, user_cover, online, cate_name
        }
        let id, mid, season, room: Int64
        let title, author, subtitle, bio: String
        let image: URL?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            func text(_ key: Key) -> String {
                c.flexString(forKey: key).replacingOccurrences(of: #"</?em\b[^>]*>"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: "&amp;", with: "&")
            }
            id = c.flexInt64(forKey: .id)
            mid = c.flexInt64(forKey: .mid)
            room = c.flexInt64(forKey: .roomid, default: c.flexInt64(forKey: .room_id))
            season = c.flexInt64(forKey: .season_id)
            title = text(.title)
            author = text(.uname)
            bio = TextFormat.count(c.flexInt64(forKey: .fans)) + " 粉丝　" + text(.usign)
            subtitle = [text(.author_name), text(.styles), text(.desc), text(.cate_name)].filter { !$0.isEmpty }.joined(separator: " · ")
            let first = try? c.decode([String].self, forKey: .image_urls).first
            image = [text(.user_cover), text(.cover), first ?? "", text(.upic)].compactMap { httpsURL($0) }.first
        }

        func entry(_ kind: SearchKind) -> SearchEntry? {
            let key: Int64
            let base: String
            switch kind {
            case .video: return nil
            case .bili_user: key = mid; base = "https://space.bilibili.com/"
            case .media_bangumi, .media_ft: key = season; base = "https://www.bilibili.com/bangumi/play/ss"
            case .live_room: key = room; base = "https://live.bilibili.com/"
            case .article: key = id; base = "https://www.bilibili.com/read/cv"
            }
            guard key > 0, let url = URL(string: base + String(key)) else { return nil }
            return SearchEntry(id: key, title: kind == .bili_user ? author : title,
                               subtitle: kind == .bili_user ? bio : kind == .live_room ? author : subtitle,
                               image: image, destination: url)
        }
    }
}

extension BiliClient {
    public func search(_ term: String, kind: SearchKind, page: Int) async throws -> (items: [SearchEntry], more: Bool) {
        await api.ensureBuvid()
        let data = try await api.getJSON(SearchPage.self, path: "/x/web-interface/wbi/search/type",
            params: ["keyword": term, "search_type": kind.rawValue, "page": String(page)],
            wbi: true, referer: "https://search.bilibili.com/")
        let rows = (data.result ?? []).compactMap { $0.entry(kind) }
        return (rows, page < data.numPages)
    }

    public func suggestions(_ term: String) async throws -> [String] {
        if term.isEmpty {
            struct Square: Decodable {
                struct Trends: Decodable {
                    struct Item: Decodable { let keyword: String }
                    let list: [Item]
                }
                let trending: Trends
            }
            let result = try await api.getJSON(Square.self, path: "/x/web-interface/wbi/search/square",
                params: ["limit":"8","platform":"web","web_location":"333.1007"], wbi: true)
            return result.trending.list.map(\.keyword)
        }
        struct Suggest: Decodable {
            struct Tags: Decodable {
                struct Tag: Decodable { let value: String }
                let tag: [Tag]?
            }
            let result: Tags?
        }
        var parts = URLComponents(string: "https://s.search.bilibili.com/main/suggest")!
        parts.queryItems = ["term":term, "highlight":"", "func":"suggest", "suggest_type":"accurate",
                            "sub_type":"tag", "main_ver":"v1"].map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpShouldHandleCookies = false
        let (data, _) = try await URLSession.shared.data(for: request)
        return try JSONDecoder().decode(Suggest.self, from: data).result?.tag?.map(\.value) ?? []
    }
}
