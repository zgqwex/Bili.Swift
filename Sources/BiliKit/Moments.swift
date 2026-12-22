import Foundation

public struct MomentAuthor: Identifiable, Sendable, Decodable {
    public let id: Int64
    public let name: String
    public let avatar: URL?
    public internal(set) var hasUpdate: Bool

    public init(id: Int64, name: String, avatar: URL?) {
        self.id = id
        self.name = name
        self.avatar = avatar
        self.hasUpdate = false
    }

    private enum Key: CodingKey { case mid, uname, name, face, has_update }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt64(forKey: .mid)
        name = c.flexString(forKey: .uname, default: c.flexString(forKey: .name))
        avatar = httpsURL(c.flexString(forKey: .face))
        hasUpdate = c.flexBool(forKey: .has_update)
    }
}

public struct MomentBody: Sendable, Decodable {
    public enum Media: Sendable {
        case video(VideoCard)
        case photos([URL])
        case preview(title: String, description: String, image: URL?, destination: URL?)
    }

    public let author: MomentAuthor?
    public let time: String
    public let text: String
    public let media: Media?
    public let kind: String

    private enum Key: CodingKey {
        case type, modules, module_author, module_dynamic, major, desc, text, pub_ts
        case archive, aid, bvid, title, cover, duration_text, stat, play, danmaku
        case draw, items, src, article, covers, jump_url, live_rcmd, content
        case common, ugc_season, pgc, epid
        case opus, summary, pics, url, rich_text_nodes, orig_text, emoji
    }
    private typealias Fields = KeyedDecodingContainer<Key>

    public init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        let modules = try root.nestedContainer(keyedBy: Key.self, forKey: .modules)
        author = try? modules.decode(MomentAuthor.self, forKey: .module_author)
        let user = try? modules.nestedContainer(keyedBy: Key.self, forKey: .module_author)
        time = TextFormat.relativeTime(user?.flexInt64(forKey: .pub_ts) ?? 0)
        let dynamic = try? modules.nestedContainer(keyedBy: Key.self, forKey: .module_dynamic)
        let major = try? dynamic?.nestedContainer(keyedBy: Key.self, forKey: .major)
        let type = root.flexString(forKey: .type)
        let description = Self.richText(dynamic, key: .desc)
        if let opus = try? major?.nestedContainer(keyedBy: Key.self, forKey: .opus) {
            let title = opus.flexString(forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = Self.richText(opus, key: .summary)
            let content = summary.isEmpty ? description : summary
            let photos = Self.images(opus, key: .pics)
            if type == "DYNAMIC_TYPE_ARTICLE" {
                kind = "专栏"
                text = content
                media = .preview(title: title.isEmpty ? "查看专栏" : title, description: "",
                                 image: photos.first, destination: Self.biliLink(opus.flexString(forKey: .jump_url)))
            } else {
                text = title.isEmpty || content.hasPrefix(title) ? content :
                    [title, content].filter { !$0.isEmpty }.joined(separator: "\n")
                kind = type == "DYNAMIC_TYPE_FORWARD" ? "转发" : (photos.isEmpty ? "文字" : "图文")
                media = photos.isEmpty ? nil : .photos(photos)
            }
        } else {
            text = description
            (kind, media) = Self.attachment(major, type: type, author: author, time: time)
        }
    }

    private static func richText(_ source: Fields?, key: Key) -> String {
        guard let fields = try? source?.nestedContainer(keyedBy: Key.self, forKey: key) else {
            return source?.flexString(forKey: key).trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        let plain = fields.flexString(forKey: .text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard plain.isEmpty, var nodes = try? fields.nestedUnkeyedContainer(forKey: .rich_text_nodes) else { return plain }
        var result = ""
        while !nodes.isAtEnd {
            guard let entry = try? nodes.superDecoder() else { break }
            guard let node = try? entry.container(keyedBy: Key.self) else { continue }
            let fragment = node.flexString(forKey: .text)
            let original = node.flexString(forKey: .orig_text)
            if !fragment.isEmpty { result += fragment }
            else if !original.isEmpty { result += original }
            else if let emoji = try? node.nestedContainer(keyedBy: Key.self, forKey: .emoji) {
                result += emoji.flexString(forKey: .text)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func images(_ source: Fields, key: Key) -> [URL] {
        guard var items = try? source.nestedUnkeyedContainer(forKey: key) else { return [] }
        var photos: [URL] = []
        while !items.isAtEnd {
            guard let entry = try? items.superDecoder() else { break }
            if let fields = try? entry.container(keyedBy: Key.self),
               let url = httpsURL(fields.flexString(forKey: .url)) ?? httpsURL(fields.flexString(forKey: .src)) {
                photos.append(url)
            }
        }
        return photos
    }

    private static func attachment(_ major: Fields?, type: String, author: MomentAuthor?, time: String) -> (String, Media?) {
        if type == "DYNAMIC_TYPE_FORWARD" { return ("转发", nil) }
        if type == "DYNAMIC_TYPE_WORD" { return ("文字", nil) }
        guard let major else { return ("动态", nil) }
        for key in [Key.archive, .ugc_season, .pgc] {
            guard let info = try? major.nestedContainer(keyedBy: Key.self, forKey: key) else { continue }
            let ep = info.flexInt64(forKey: .epid)
            let bv = info.flexString(forKey: .bvid)
            let id = bv.isEmpty && ep > 0 ? "ep\(ep)" : bv
            let title = info.flexString(forKey: .title)
            let cover = httpsURL(info.flexString(forKey: .cover))
            let kind = key == .pgc ? "番剧" : "视频"
            guard !id.isEmpty else {
                return (kind, .preview(title: title, description: "", image: cover,
                                       destination: biliLink(info.flexString(forKey: .jump_url))))
            }
            let stat = try? info.nestedContainer(keyedBy: Key.self, forKey: .stat)
            let card = VideoCard(id: id, title: title.isEmpty ? id : title, coverURL: cover,
                authorName: author?.name ?? "", authorAvatarURL: author?.avatar,
                durationText: info.flexString(forKey: .duration_text),
                playCountText: stat?.flexString(forKey: .play) ?? "",
                danmakuCountText: stat?.flexString(forKey: .danmaku) ?? "",
                publishText: time, aid: info.flexInt64(forKey: .aid), authorMid: author?.id)
            return (kind, .video(card))
        }
        if let draw = try? major.nestedContainer(keyedBy: Key.self, forKey: .draw) {
            let photos = images(draw, key: .items)
            return photos.isEmpty ? ("文字", nil) : ("图文", .photos(photos))
        }
        if let live = try? major.nestedContainer(keyedBy: Key.self, forKey: .live_rcmd),
           let info = try? JSONDecoder().decode(Live.self, from: Data(live.flexString(forKey: .content).utf8)).live_play_info {
            return ("直播", .preview(title: info.title.isEmpty ? "直播间" : info.title, description: info.area,
                                     image: info.cover, destination: info.id > 0 ? info.url : nil))
        }
        for key in [Key.article, .common] {
            guard let info = try? major.nestedContainer(keyedBy: Key.self, forKey: key) else { continue }
            let covers = try? info.decode([String].self, forKey: .covers)
            return (key == .article ? "专栏" : "动态",
                    .preview(title: info.flexString(forKey: .title), description: info.flexString(forKey: .desc),
                             image: httpsURL(covers?.first ?? info.flexString(forKey: .cover)),
                             destination: biliLink(info.flexString(forKey: .jump_url))))
        }
        return ("动态", nil)
    }

    private struct Live: Decodable {
        let live_play_info: LiveRoom
    }

    private static func biliLink(_ string: String) -> URL? {
        guard let url = httpsURL(string), url.scheme == "https", let host = url.host?.lowercased(),
              host == "bilibili.com" || host.hasSuffix(".bilibili.com") else { return nil }
        return url
    }
}

public struct Moment: Identifiable, Sendable, Decodable {
    public let id: String
    public let body: MomentBody
    public let original: MomentBody?
    public let target: CommentTarget?
    public let liked: Bool
    public let likeCount: Int64
    public let likes: String
    public let replies: String
    public let forwards: String
    public let url: URL

    private enum Key: CodingKey {
        case basic, comment_type, comment_id_str, comment_id, status
        case id_str, id, orig, modules, module_stat, like, comment, forward, count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        body = try MomentBody(from: decoder)
        // Only one level, even when the original was itself a forwarded post.
        original = try? c.decode(MomentBody.self, forKey: .orig)
        let number = c.flexString(forKey: .id_str, default: c.flexString(forKey: .id))
        if !number.isEmpty, number.utf8.allSatisfy({ (48...57).contains($0) }) {
            id = number
            url = URL(string: "https://t.bilibili.com/")!.appendingPathComponent(number)
        } else if case .video(let card) = body.media {
            id = card.id
            url = card.episodeURL ?? VideoLink.url(for: card.id)
        } else {
            throw BiliError.decode("动态缺少编号")
        }
        let modules = try c.nestedContainer(keyedBy: Key.self, forKey: .modules)
        let stat = try? modules.nestedContainer(keyedBy: Key.self, forKey: .module_stat)
        func count(_ key: Key) -> String {
            let field = try? stat?.nestedContainer(keyedBy: Key.self, forKey: key)
            return TextFormat.count(field?.flexInt64(forKey: .count) ?? 0)
        }
        let basic = try? c.nestedContainer(keyedBy: Key.self, forKey: .basic)
        let oid = basic?.flexInt64(forKey: .comment_id_str, default: basic?.flexInt64(forKey: .comment_id) ?? 0) ?? 0
        let type = basic?.flexInt(forKey: .comment_type) ?? 0
        if oid > 0 && type > 0 { target = CommentTarget(oid, type: type) }
        else if original == nil, case .video(let video) = body.media, let aid = video.aid, aid > 0 {
            target = CommentTarget(aid)
        } else { target = Int64(id).map { CommentTarget($0, type: 17) } }
        let like = try? stat?.nestedContainer(keyedBy: Key.self, forKey: .like)
        liked = like?.flexBool(forKey: .status) ?? false
        likeCount = like?.flexInt64(forKey: .count) ?? 0
        likes = count(.like)
        replies = count(.comment)
        forwards = count(.forward)
    }
}

struct FollowingDTO: Decodable {
    let posts: [Moment]
    let offset: String?
    let hasMore: Bool
    var cards: [VideoCard] {
        posts.compactMap { post in
            if case .video(let card) = post.body.media { return card }
            return nil
        }
    }

    private enum Key: CodingKey { case items, offset, has_more }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        let cursor = root.flexString(forKey: .offset)
        offset = cursor.isEmpty ? nil : cursor
        hasMore = root.flexBool(forKey: .has_more)
        if root.contains(.items), try root.decodeNil(forKey: .items), !hasMore {
            posts = []
            return
        }
        var entries = try root.nestedUnkeyedContainer(forKey: .items)
        var list: [Moment] = []
        while !entries.isAtEnd {
            let entry = try entries.superDecoder()
            if let post = try? Moment(from: entry) { list.append(post) }
        }
        posts = list
    }
}

extension BiliClient {
    func followingPage(videoOnly: Bool, author: Int64? = nil, page: Int, offset: String?) async throws -> FollowingDTO {
        guard let account = currentUser?.id else { throw BiliError.notLoggedIn }
        await api.ensureBuvid()
        try Task.checkCancellation()
        var params = ["type": videoOnly ? "video" : "all", "page": String(max(1, page))]
        // Without the opus format, some text posts arrive as empty draw.items with a null desc.
        if !videoOnly { params["features"] = "itemOpusStyle" }
        if let offset { params["offset"] = offset }
        if let author, author > 0 { params["host_mid"] = String(author) }
        let result = try await api.getJSON(FollowingDTO.self, path: "/x/polymer/web-dynamic/v1/feed/all",
            params: params, referer: "https://t.bilibili.com/")
        guard currentUser?.id == account else { throw BiliError.expired }
        return result
    }

    func momentAuthors() async throws -> [MomentAuthor] {
        guard let account = currentUser?.id else { throw BiliError.notLoggedIn }
        struct Portal: Decodable { let up_list: [MomentAuthor] }
        let portal = try await api.getJSON(Portal.self, path: "/x/polymer/web-dynamic/v1/portal",
                                          referer: "https://t.bilibili.com/")
        guard currentUser?.id == account else { throw BiliError.expired }
        var seen = Set<Int64>()
        return portal.up_list.filter { $0.id > 0 && seen.insert($0.id).inserted }
    }
}
