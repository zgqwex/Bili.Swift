import Foundation

public struct CreatorProfile: Decodable, Sendable {
    public let bio: String
    public let followers: String
    public let uploads: Int

    public static func url(for mid: Int64) -> URL? {
        guard mid > 0 else { return nil }
        return URL(string: "https://space.bilibili.com/\(mid)")
    }

    private enum Key: CodingKey { case card, sign, follower, archive_count }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Key.self)
        let card = try data.nestedContainer(keyedBy: Key.self, forKey: .card)
        bio = card.flexString(forKey: .sign).trimmingCharacters(in: .whitespacesAndNewlines)
        followers = TextFormat.count(data.flexInt64(forKey: .follower))
        uploads = data.flexInt(forKey: .archive_count)
    }
}

extension BiliClient {
    public func creatorProfile(mid: Int64) async throws -> CreatorProfile {
        guard let space = CreatorProfile.url(for: mid) else { throw BiliError.decode("缺少 UP 主编号") }
        return try await api.getJSON(CreatorProfile.self, path: "/x/web-interface/card",
                                     params: ["mid": String(mid)], referer: space.absoluteString)
    }

    public func creatorVideos(mid: Int64, page: Int, keyword: String = "") async throws -> VideoResults {
        guard let space = CreatorProfile.url(for: mid) else { throw BiliError.decode("缺少 UP 主编号") }
        await api.ensureBuvid()
        try Task.checkCancellation()
        let result = try await api.getJSON(CreatorUploads.self, path: "/x/space/wbi/arc/search",
            params: ["mid": String(mid), "pn": String(max(1, page)), "ps": "30", "order": "pubdate", "keyword": keyword],
            wbi: true, referer: space.absoluteString)
        return result.videos
    }
}

struct CreatorUploads: Decodable {
    let videos: VideoResults
    private enum Key: CodingKey {
        case page, count, pn, ps, list, vlist, aid, bvid, title, author, pic, length, play, video_review, created
    }

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Key.self)
        let page = try data.nestedContainer(keyedBy: Key.self, forKey: .page)
        let list = try data.nestedContainer(keyedBy: Key.self, forKey: .list)
        var entries = try list.nestedUnkeyedContainer(forKey: .vlist)
        var cards: [VideoCard] = []
        while !entries.isAtEnd {
            let entry = try entries.superDecoder()
            guard let item = try? entry.container(keyedBy: Key.self),
                  let id = VideoLink.parse(item.flexString(forKey: .bvid)) else { continue }
            cards.append(VideoCard(id: id, title: item.flexString(forKey: .title),
                coverURL: httpsURL(item.flexString(forKey: .pic)), authorName: item.flexString(forKey: .author),
                authorAvatarURL: nil, durationText: item.flexString(forKey: .length),
                playCountText: TextFormat.count(item.flexInt64(forKey: .play)),
                danmakuCountText: TextFormat.count(item.flexInt64(forKey: .video_review)),
                publishText: TextFormat.relativeTime(item.flexInt64(forKey: .created)),
                aid: item.flexInt64(forKey: .aid)))
        }
        let number = max(1, page.flexInt(forKey: .pn))
        let size = max(1, page.flexInt(forKey: .ps, default: 30))
        let total = page.flexInt(forKey: .count)
        videos = VideoResults(cards, more: !cards.isEmpty && total > 0 && number <= (total - 1) / size)
    }
}
