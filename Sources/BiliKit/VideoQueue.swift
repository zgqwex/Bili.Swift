import Foundation

/// An explicit list has a stable order across changes of BV and quality.
public struct VideoQueue: Sendable {
    public let title: String
    public let videos: [VideoCard]

    public init(_ title: String, videos: [VideoCard]) {
        self.title = title
        var seen = Set<String>()
        self.videos = videos.filter { VideoLink.parse($0.id) != nil && seen.insert($0.id).inserted }
    }

    public func neighbor(of id: String, offset: Int) -> VideoCard? {
        guard let index = videos.firstIndex(where: { $0.id == id }),
              videos.indices.contains(index + offset) else { return nil }
        return videos[index + offset]
    }
}

struct SeasonDTO: Decodable {
    let queue: VideoQueue
    enum Key: CodingKey { case title, sections, episodes, arc, bvid, aid }
    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        var sections = try root.nestedUnkeyedContainer(forKey: .sections)
        var entries = [VideoCard]()
        while !sections.isAtEnd {
            let section = try sections.nestedContainer(keyedBy: Key.self)
            guard var episodes = try? section.nestedUnkeyedContainer(forKey: .episodes) else { continue }
            while !episodes.isAtEnd {
                let episode = try episodes.nestedContainer(keyedBy: Key.self)
                let arc = try? episode.decode(FeedItemDTO.self, forKey: .arc)
                let id = episode.flexString(forKey: .bvid, default: arc?.bvid ?? "")
                if let card = arc?.card, card.id == id, !card.title.isEmpty {
                    entries.append(card)
                } else {
                    entries.append(VideoCard(id: id, title: episode.flexString(forKey: .title, default: id),
                        coverURL: arc?.card.coverURL, authorName: arc?.authorName ?? "", authorAvatarURL: nil,
                        durationText: arc?.card.durationText ?? "", playCountText: "", danmakuCountText: "",
                        aid: episode.flexInt64(forKey: .aid)))
                }
            }
        }
        queue = VideoQueue(root.flexString(forKey: .title, default: "视频合集"), videos: entries)
    }
}

extension BiliClient {
    public func curatedQueue() async throws -> VideoQueue {
        await api.ensureBuvid()
        let feed = try await api.getJSON(FeedDTO.self, path: "/x/web-interface/index/top/feed/rcmd",
            params: ["fresh_idx":"1", "ps":"10", "plat":"1", "feed_version":"CLIENT_SELECTED",
                     "fresh_type":"0", "web_location":"bilibili-electron"])
        let queue = VideoQueue("精选推荐", videos: feed.items.map(\.card))
        guard !queue.videos.isEmpty else { throw BiliError.decode("精选列表为空，请重试") }
        return queue
    }

    public func relatedVideos(_ bvid: String) async throws -> [VideoCard] {
        let data = try await api.getJSON([FeedItemDTO].self, path: "/x/web-interface/archive/related",
            params: ["bvid":bvid], referer: VideoLink.url(for: bvid).absoluteString)
        return VideoQueue("相关推荐", videos: data.map(\.card).filter { $0.id != bvid }).videos
    }
}
