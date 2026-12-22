import Foundation

public struct CommentTarget: Sendable, Hashable {
    public let oid: Int64
    public let type: Int
    public init(_ oid: Int64, type: Int = 1) { self.oid = oid; self.type = type }
    var fields: [String: String] { ["oid": String(oid), "type": String(type)] }
}

public struct FollowGroup: Decodable, Identifiable, Sendable {
    public let tagid: Int
    public let name: String
    public var id: Int { tagid }

    private enum Key: CodingKey { case tagid, name }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        tagid = c.flexInt(forKey: .tagid)
        name = c.flexString(forKey: .name, default: "默认分组")
    }
}

extension BiliClient {
    public func postComment(_ message: String, target: CommentTarget, root: Int64? = nil,
                            parent: Int64? = nil, account: Int64) async throws {
        var fields = target.fields
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 1000, target.oid > 0 else { throw BiliError.decode("请填写 1 至 1000 字评论") }
        fields["message"] = text
        fields["plat"] = "1"
        if let root {
            fields["root"] = String(root)
            fields["parent"] = String(parent ?? root)
        }
        try await postAuthenticated("/x/v2/reply/add", fields: fields, account: account, referer: "https://www.bilibili.com/")
    }

    public func likeComment(_ id: Int64, target: CommentTarget, like: Bool, account: Int64) async throws {
        var fields = target.fields
        fields["rpid"] = String(id)
        fields["action"] = like ? "1" : "0"
        try await postAuthenticated("/x/v2/reply/action", fields: fields, account: account, referer: "https://www.bilibili.com/")
    }

    public func sendDanmaku(_ message: String, video: VideoDetail, cid: Int64, seconds: Double,
                            mode: Int, size: Int, color: Int, account: Int64) async throws {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 100, [1,4,5].contains(mode), [18,25].contains(size),
              (0...0xffffff).contains(color), video.pages.contains(where: { $0.id == cid }),
              seconds.isFinite, seconds >= 0, seconds < Double(Int32.max) / 1000 else {
            throw BiliError.decode("请检查弹幕内容、时间和样式")
        }
        let fields = ["type": "1", "oid": String(cid), "pid": String(video.aid), "msg": text,
                      "progress": String(Int(seconds * 1000)), "mode": String(mode), "pool": "0",
                      "rnd": String(Int64(Date().timeIntervalSince1970 * 1_000_000)), "color": String(color),
                      "fontsize": String(size), "platform": "1"]
        try await postAuthenticated("/x/v2/dm/post", fields: fields, account: account,
                                    referer: VideoLink.url(for: video.bvid).absoluteString)
    }

    public func likeMoment(_ id: String, like: Bool, account: Int64) async throws {
        guard let number = Int64(id), number > 0 else { throw BiliError.decode("动态编号不可用") }
        let data = try JSONSerialization.data(withJSONObject: ["dyn_id_str": id, "up": like ? 1 : 2, "spmid": "333.1365"])
        try await postAuthenticated("/x/dynamic/feed/dyn/thumb", fields: [:], account: account,
                                    referer: "https://t.bilibili.com/", jsonBody: data)
    }

    public func creatorMoments(mid: Int64, offset: String?) async throws -> (posts: [Moment], next: String?) {
        await api.ensureBuvid()
        let data = try await api.getJSON(FollowingDTO.self, path: "/x/polymer/web-dynamic/v1/feed/space",
            params: ["host_mid": String(mid), "offset": offset ?? "", "features": "itemOpusStyle"],
            wbi: true, referer: CreatorProfile.url(for: mid)?.absoluteString)
        return (data.posts, data.hasMore && data.offset != offset ? data.offset : nil)
    }

    public func isFollowing(_ mid: Int64) async throws -> Bool {
        struct Status: Decodable { let attribute: Int }
        let data = try await api.getJSON(Status.self, path: "/x/relation", params: ["fid": String(mid)])
        return [1, 2, 6].contains(data.attribute)
    }

    public func follow(_ mid: Int64, enabled: Bool, account: Int64) async throws {
        guard mid > 0, account != mid else { throw BiliError.decode("无效的关注对象") }
        try await postAuthenticated("/x/relation/modify",
            fields: ["fid": String(mid), "act": enabled ? "1" : "2", "re_src": "11"],
            account: account, referer: CreatorProfile.url(for: mid)?.absoluteString)
    }

    public func followGroups() async throws -> [FollowGroup] {
        try await api.getJSON([FollowGroup].self, path: "/x/relation/tags")
    }

    public func contacts(fans: Bool, group: Int?, page: Int) async throws -> (users: [MomentAuthor], more: Bool) {
        guard let mid = currentUser?.id else { throw BiliError.notLoggedIn }
        var params = ["vmid": String(mid), "pn": String(page), "ps": "50"]
        if let group, !fans {
            params["tagid"] = String(group)
            params["mid"] = String(mid)
            let users = try await api.getJSON([MomentAuthor].self, path: "/x/relation/tag", params: params)
            return (users, users.count == 50)
        }
        struct Contacts: Decodable { let list: [MomentAuthor]?; let total: Int? }
        let data = try await api.getJSON(Contacts.self, path: fans ? "/x/relation/followers" : "/x/relation/followings",
            params: params, referer: CreatorProfile.url(for: mid)?.absoluteString)
        let users = data.list ?? []
        return (users, !users.isEmpty && (data.total.map { $0 > page * 50 } ?? (users.count == 50)))
    }
}
