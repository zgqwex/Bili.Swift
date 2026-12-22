import Foundation

public struct FavoriteFolder: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case created, collected, season }
    public let mediaID: Int64
    public let title: String
    public let count: Int
    public let kind: Kind
    public let containsVideo: Bool
    public var id: String { "\(kind.rawValue)-\(mediaID)" }
}

struct FoldersDTO: Decodable {
    let folders: [FavoriteFolder]
    let hasMore: Bool
    private enum Key: CodingKey { case list, has_more, id, type, title, media_count, fav_state }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        hasMore = root.flexBool(forKey: .has_more)
        guard try !root.decodeNil(forKey: .list) else { folders = []; return }
        var list = try root.nestedUnkeyedContainer(forKey: .list)
        var result = [FavoriteFolder]()
        while !list.isAtEnd {
            let entry = try list.superDecoder()
            guard let c = try? entry.container(keyedBy: Key.self) else { continue }
            let id = c.flexInt64(forKey: .id)
            guard id > 0 else { continue }
            let kind: FavoriteFolder.Kind = c.flexInt(forKey: .type) == 21 ? .season : .collected
            result.append(FavoriteFolder(mediaID: id, title: c.flexString(forKey: .title),
                count: c.flexInt(forKey: .media_count), kind: kind, containsVideo: c.flexBool(forKey: .fav_state)))
        }
        folders = result
    }

    // Folder ownership comes from the endpoint, not the optional "type" field.
    var created: [FavoriteFolder] {
        folders.map { FavoriteFolder(mediaID: $0.mediaID, title: $0.title, count: $0.count,
                                     kind: .created, containsVideo: $0.containsVideo) }
    }
}

struct FavoriteVideosDTO: Decodable {
    let cards: [VideoCard]
    let hasMore: Bool
    private enum Key: CodingKey {
        case medias, has_more, id, bvid, bv_id, type, attr, title, cover, duration
        case upper, mid, name, face, cnt_info, play, danmaku, fav_time, pubtime
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        hasMore = root.flexBool(forKey: .has_more)
        guard try !root.decodeNil(forKey: .medias) else { cards = []; return }
        var list = try root.nestedUnkeyedContainer(forKey: .medias)
        var result = [VideoCard]()
        while !list.isAtEnd {
            let entry = try list.superDecoder()
            guard let c = try? entry.container(keyedBy: Key.self),
                  c.flexInt(forKey: .type, default: 2) == 2, c.flexInt(forKey: .attr) & 1 == 0 else { continue }
            let bvid = [c.flexString(forKey: .bvid), c.flexString(forKey: .bv_id)].first { $0.hasPrefix("BV") }
            guard let bvid else { continue }
            let upper = try? c.nestedContainer(keyedBy: Key.self, forKey: .upper)
            let stats = try? c.nestedContainer(keyedBy: Key.self, forKey: .cnt_info)
            let added = c.flexInt64(forKey: .fav_time)
            result.append(VideoCard(id: bvid, title: c.flexString(forKey: .title),
                coverURL: httpsURL(c.flexString(forKey: .cover)), authorName: upper?.flexString(forKey: .name) ?? "",
                authorAvatarURL: httpsURL(upper?.flexString(forKey: .face) ?? ""),
                durationText: TextFormat.durationText(seconds: c.flexInt(forKey: .duration)),
                playCountText: stats.map { TextFormat.count($0.flexInt64(forKey: .play)) } ?? "",
                danmakuCountText: stats.map { TextFormat.count($0.flexInt64(forKey: .danmaku)) } ?? "",
                publishText: TextFormat.relativeTime(added > 0 ? added : c.flexInt64(forKey: .pubtime)),
                aid: c.flexInt64(forKey: .id), authorMid: upper?.flexInt64(forKey: .mid)))
        }
        cards = result
    }
}

struct WatchLaterDTO: Decodable {
    let cards: [VideoCard]
    private enum Key: CodingKey { case list }
    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        guard try !root.decodeNil(forKey: .list) else { cards = []; return }
        var list = try root.nestedUnkeyedContainer(forKey: .list)
        var result = [VideoCard]()
        while !list.isAtEnd {
            let entry = try list.superDecoder()
            guard let item = try? FeedItemDTO(from: entry), item.bvid.hasPrefix("BV"), item.avId > 0 else { continue }
            result.append(item.card)
        }
        cards = result
    }
}

struct HistoryCursor: Equatable, Sendable {
    let maxID: Int64
    let viewAt: Int64
    let business: String
}

struct HistoryDTO: Decodable {
    let records: [WatchRecord]
    let next: HistoryCursor?
    private enum Key: CodingKey {
        case cursor, max, view_at, business, list, history, oid, bvid, cid, page, epid, badge, show_title
        case title, cover, author_mid, author_name, author_face, duration, progress
    }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Key.self)
        guard try !root.decodeNil(forKey: .list) else { records = []; next = nil; return }
        var list = try root.nestedUnkeyedContainer(forKey: .list)
        if !list.isAtEnd, let cursor = try? root.nestedContainer(keyedBy: Key.self, forKey: .cursor),
           cursor.flexInt64(forKey: .view_at) > 0 {
            next = HistoryCursor(maxID: cursor.flexInt64(forKey: .max), viewAt: cursor.flexInt64(forKey: .view_at),
                                 business: cursor.flexString(forKey: .business))
        } else {
            next = nil
        }
        var result = [WatchRecord]()
        while !list.isAtEnd {
            let entry = try list.superDecoder()
            guard let c = try? entry.container(keyedBy: Key.self),
                  let h = try? c.nestedContainer(keyedBy: Key.self, forKey: .history) else { continue }
            let id: String
            let aid: Int64?
            switch h.flexString(forKey: .business) {
            case "archive":
                id = h.flexString(forKey: .bvid)
                guard id.hasPrefix("BV") else { continue }
                aid = h.flexInt64(forKey: .oid)
            case "pgc" where h.flexInt64(forKey: .epid) > 0:
                id = "ep\(h.flexInt64(forKey: .epid))"
                aid = nil
            default: continue
            }
            let duration = max(0, c.flexInt(forKey: .duration))
            let progress = c.flexInt(forKey: .progress)
            let show = c.flexString(forKey: .show_title)
            let card = VideoCard(id: id, title: aid == nil && !show.isEmpty ? show : c.flexString(forKey: .title),
                coverURL: httpsURL(c.flexString(forKey: .cover)),
                authorName: c.flexString(forKey: aid == nil ? .badge : .author_name),
                authorAvatarURL: httpsURL(c.flexString(forKey: .author_face)),
                durationText: TextFormat.durationText(seconds: duration),
                playCountText: "", danmakuCountText: "", aid: aid, authorMid: c.flexInt64(forKey: .author_mid))
            result.append(WatchRecord(card: card, cid: h.flexInt64(forKey: .cid), part: max(1, h.flexInt(forKey: .page)),
                seconds: progress == -1 ? duration : max(0, progress), duration: duration,
                date: Date(timeIntervalSince1970: TimeInterval(c.flexInt64(forKey: .view_at)))))
        }
        records = result
    }
}

struct LastPlayDTO: Decodable {
    let cid: Int64
    let seconds: Int
    private enum Key: CodingKey { case last_play_cid, last_play_time }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        cid = c.flexInt64(forKey: .last_play_cid)
        seconds = max(0, c.flexInt(forKey: .last_play_time) / 1000)
    }
}
