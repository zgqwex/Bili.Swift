import Foundation

public enum LiveLink {
    public static func roomID(_ text: String) -> Int64? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = value.hasPrefix("live.bilibili.com/") ? "https://" + value : value
        guard let url = URL(string: link), ["http", "https"].contains(url.scheme?.lowercased()),
              url.host?.lowercased() == "live.bilibili.com", url.user == nil, url.password == nil else { return nil }
        var parts = url.path.split(separator: "/")
        if parts.first == "blanc" { parts.removeFirst() }
        guard parts.count == 1, let raw = parts.first, raw.allSatisfy(\.isNumber),
              let number = Int64(raw), number > 0 else { return nil }
        return number
    }

    public static func url(_ room: Int64) -> URL { URL(string: "https://live.bilibili.com/\(room)")! }
}

public struct LiveArea: Identifiable, Decodable, Sendable {
    public let id: Int
    public let name: String
    public let children: [LiveArea]

    private enum Key: CodingKey { case id, name, list }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt(forKey: .id)
        name = c.flexString(forKey: .name)
        children = try c.decodeIfPresent([LiveArea].self, forKey: .list)?.filter { $0.id > 0 && !$0.name.isEmpty } ?? []
    }
}

public enum LiveFeed: Hashable, Sendable {
    case recommended, following
    case area(parent: Int, child: Int, newest: Bool)
}

public struct LiveRoom: Identifiable, Decodable, Sendable {
    public let id: Int64
    public let uid: Int64
    public let title: String
    public let name: String
    public let area: String
    public let cover: URL?
    public let avatar: URL?
    public let popularity: Int64
    public let status: Int
    fileprivate let followed: Bool
    public var url: URL { LiveLink.url(id) }

    private enum Key: CodingKey {
        case roomid, room_id, uid, uname, nickname, title, area_v2_name, area_name, face
        case cover, user_cover, cover_from_user, keyframe, online, live_status, follow_status
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func first(_ keys: Key...) -> String {
            keys.lazy.map { c.flexString(forKey: $0) }.first { !$0.isEmpty } ?? ""
        }
        id = c.flexInt64(forKey: .roomid, default: c.flexInt64(forKey: .room_id))
        uid = c.flexInt64(forKey: .uid)
        name = first(.uname, .nickname)
        title = c.flexString(forKey: .title)
        area = first(.area_v2_name, .area_name)
        cover = httpsURL(first(.cover, .user_cover, .cover_from_user, .keyframe))
        avatar = httpsURL(c.flexString(forKey: .face))
        popularity = c.flexInt64(forKey: .online)
        status = c.flexInt(forKey: .live_status, default: 1)
        followed = c.flexBool(forKey: .follow_status)
    }
}

struct LiveList: Decodable {
    let rooms: [LiveRoom]
    let count: Int
    let isRecommendation: Bool
    private enum Key: CodingKey { case list, rooms, recommend_room_list, count }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        isRecommendation = c.contains(.recommend_room_list)
        count = c.flexInt(forKey: .count, default: -1)
        // A web recommendation batch can include other rails. Never use one as a fallback.
        let rows = isRecommendation
            ? try c.decodeIfPresent([LiveRoom].self, forKey: .recommend_room_list)
            : try c.decodeIfPresent([LiveRoom].self, forKey: .rooms) ?? c.decodeIfPresent([LiveRoom].self, forKey: .list)
        guard let rows else {
            if count == 0 { rooms = []; return }
            throw BiliError.decode("缺少直播间列表")
        }
        var seen = Set<Int64>()
        rooms = rows.filter { $0.id > 0 && $0.status == 1 && seen.insert($0.id).inserted }
    }
}

extension BiliClient {
    func liveRequest<T: Decodable>(_ type: T.Type, _ path: String, _ params: [String: String],
                                   room: Int64? = nil) async throws -> T {
        try await api.getJSON(type, path: path, params: params, base: "https://api.live.bilibili.com",
            referer: room.map { LiveLink.url($0).absoluteString } ?? "https://live.bilibili.com/", timeout: 10)
    }

    public func liveAreas() async throws -> [LiveArea] {
        struct Areas: Decodable { let data: [LiveArea] }
        let result = try await liveRequest(Areas.self, "/xlive/web-interface/v1/index/getWebAreaList", ["source_id":"2"])
        let areas = result.data.filter { $0.id > 0 && !$0.name.isEmpty }
        guard !areas.isEmpty else { throw BiliError.decode("暂无直播分区") }
        return areas
    }

    public func liveRooms(_ feed: LiveFeed, page: Int) async throws -> (rooms: [LiveRoom], more: Bool) {
        let size = 30
        let number = max(1, page)
        var params = ["page": String(number), "page_size": String(size)]
        let result: LiveList
        switch feed {
        case .recommended:
            params["platform"] = "web"
            result = try await liveRequest(LiveList.self, "/xlive/web-interface/v1/webMain/getList", params)
            guard result.isRecommendation else { throw BiliError.decode("缺少推荐直播列表") }
            // webMain returns small rotating batches even when page_size is larger.
            // A batch of followed hosts should advance the cursor, not end the feed.
            return (result.rooms.filter { !$0.followed }, !result.rooms.isEmpty)
        case .following:
            guard let uid = currentUser?.id else { throw BiliError.notLoggedIn }
            result = try await liveRequest(LiveList.self, "/xlive/web-ucenter/v1/xfetter/GetWebList", params)
            guard currentUser?.id == uid else { throw CancellationError() }
        case let .area(parent, child, newest):
            params["parent_area_id"] = String(parent)
            params["area_id"] = String(child)
            params["sort_type"] = newest ? "live_time" : "online"
            params["device"] = "phone"
            result = try await liveRequest(LiveList.self, "/room/v3/Area/getRoomList", params)
        }
        let more = result.count < 0 ? result.rooms.count == size : number * size < result.count
        return (result.rooms, more && !result.rooms.isEmpty)
    }

    public func liveInfo(_ room: Int64) async throws -> LiveRoom {
        try await liveRequest(LiveRoom.self, "/room/v1/Room/get_info", ["room_id":String(room)], room: room)
    }

    public func liveHost(uid: Int64) async throws -> MomentAuthor {
        struct Host: Decodable {
            struct Info: Decodable { let uname: String; let face: String? }
            let info: Info
        }
        let result = try await liveRequest(Host.self, "/live_user/v1/Master/info", ["uid":String(uid)])
        return MomentAuthor(id: uid, name: result.info.uname, avatar: httpsURL(result.info.face ?? ""))
    }
}
