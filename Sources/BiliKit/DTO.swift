import Foundation

/// 图片 URL 归一化：B 站接口常返回 `http://` 或 `//host/...`，
/// macOS ATS 拦截明文 HTTP，统一升级为 https（hdslb 等 CDN 均支持）。
func httpsURL(_ raw: String) -> URL? {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("//") { text = "https:" + text }
    if text.hasPrefix("http://") { text = "https://" + text.dropFirst(7) }
    guard !text.isEmpty else { return nil }
    return URL(string: text)
}


// MARK: - 容错解码

/// B 站 JSON 数字/字符串混用，全部走这些容错读取；缺字段给默认值不崩。
extension KeyedDecodingContainer {
    func flexInt(forKey key: Key, default def: Int = 0) -> Int {
        Int(flexInt64(forKey: key, default: Int64(def)))
    }

    func flexInt64(forKey key: Key, default def: Int64 = 0) -> Int64 {
        if let v = try? decode(Int64.self, forKey: key) { return v }
        if let s = try? decode(String.self, forKey: key) {
            if let v = Int64(s) { return v }
            if let d = Double(s), let v = Int64(exactly: d.rounded(.towardZero)) { return v }
        }
        if let d = try? decode(Double.self, forKey: key), let v = Int64(exactly: d.rounded(.towardZero)) { return v }
        return def
    }

    func flexDouble(forKey key: Key, default def: Double = 0) -> Double {
        if let v = try? decode(Double.self, forKey: key) { return v }
        if let s = try? decode(String.self, forKey: key), let v = Double(s) { return v }
        return def
    }

    func flexString(forKey key: Key, default def: String = "") -> String {
        if let v = try? decode(String.self, forKey: key) { return v }
        if let v = try? decode(Int64.self, forKey: key) { return String(v) }
        return def
    }

    func flexBool(forKey key: Key, default def: Bool = false) -> Bool {
        if let v = try? decode(Bool.self, forKey: key) { return v }
        if let v = try? decode(Int.self, forKey: key) { return v != 0 }
        if let v = try? decode(String.self, forKey: key) {
            return ["1", "true", "True"].contains(v)
        }
        return def
    }
}

// MARK: - 接口通用信封

struct BiliEnvelope<T: Decodable>: Decodable {
    let code: Int
    let message: String
    let data: T?

    enum CodingKeys: String, CodingKey {
        case code, message, data
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.flexInt(forKey: .code, default: -1)
        message = c.flexString(forKey: .message)
        // A successful response with a mismatched field is not an empty payload.
        // For API errors, keep the original status even if data has a different shape.
        if code == 0 {
            data = try c.decodeIfPresent(T.self, forKey: .data)
        } else {
            data = try? c.decode(T.self, forKey: .data)
        }
    }
}

// MARK: - 登录 / 用户

struct NavDTO: Decodable {
    let isLogin: Bool
    let mid: Int64
    let uname: String
    let face: String
    let level: Int
    let vipStatus: Bool
    let imgUrl: String
    let subUrl: String

    enum CodingKeys: String, CodingKey {
        case isLogin, mid, uname, face, vipStatus
        case levelInfo = "level_info"
        case wbiImg = "wbi_img"
    }

    enum LevelKeys: String, CodingKey { case currentLevel = "current_level" }
    enum WbiKeys: String, CodingKey {
        case imgUrl = "img_url"
        case subUrl = "sub_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isLogin = c.flexBool(forKey: .isLogin)
        mid = c.flexInt64(forKey: .mid)
        uname = c.flexString(forKey: .uname)
        face = c.flexString(forKey: .face)
        vipStatus = c.flexBool(forKey: .vipStatus)
        if let lv = try? c.nestedContainer(keyedBy: LevelKeys.self, forKey: .levelInfo) {
            level = lv.flexInt(forKey: .currentLevel)
        } else {
            level = 0
        }
        if let wbi = try? c.nestedContainer(keyedBy: WbiKeys.self, forKey: .wbiImg) {
            imgUrl = wbi.flexString(forKey: .imgUrl)
            subUrl = wbi.flexString(forKey: .subUrl)
        } else {
            imgUrl = ""
            subUrl = ""
        }
    }

    var user: BiliUser? {
        guard isLogin else { return nil }
        return BiliUser(
            id: mid,
            name: uname,
            avatarURL: httpsURL(face),
            level: level,
            vipStatus: vipStatus
        )
    }
}

struct QRGenerateDTO: Decodable {
    let url: String
    let qrcodeKey: String

    enum CodingKeys: String, CodingKey {
        case url
        case qrcodeKey = "qrcode_key"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.flexString(forKey: .url)
        qrcodeKey = c.flexString(forKey: .qrcodeKey)
    }
}

struct QRPollDTO: Decodable {
    let url: String
    let code: Int
    let message: String

    enum CodingKeys: String, CodingKey {
        case url, code, message
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.flexString(forKey: .url)
        code = c.flexInt(forKey: .code, default: -1)
        message = c.flexString(forKey: .message)
    }
}

// MARK: - 推荐流

struct FeedDTO: Decodable {
    let items: [FeedItemDTO]
    let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case items = "item"
        case noMore = "no_more"
        case list // 接口 /x/web-interface/popular 用 list
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasMore = !c.flexBool(forKey: .noMore)
        if let v = try? c.decode([FeedItemDTO].self, forKey: .items) {
            items = v
        } else {
            items = try c.decode([FeedItemDTO].self, forKey: .list)
        }
    }
}

struct FeedItemDTO: Decodable {
    let avId: Int64
    let bvid: String
    let cid: Int64
    let goto: String
    let reason: String?
    let title: String
    let cover: String
    let duration: Int
    /// 时长可能是 "12:34" 文本，保留原文
    let durationRaw: String
    let playCount: Int64
    let danmakuCount: Int64
    let authorName: String
    let authorMid: Int64
    let authorFace: String
    let pubdate: Int64

    enum CodingKeys: String, CodingKey {
        case bvid, cid, goto, title, duration, stat, owner, pubdate, author, coverURL = "cover"
        case reason = "rcmd_reason"
        case avId = "id"
        case aid // popular 的 av 号字段叫 aid
        case cover = "pic"
    }

    enum StatKeys: String, CodingKey {
        case view, danmaku
    }

    enum OwnerKeys: String, CodingKey {
        case name, face
        case mid
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // rcmd 用 id，popular 用 aid
        var idValue = c.flexInt64(forKey: .avId)
        if idValue == 0 { idValue = c.flexInt64(forKey: .aid) }
        avId = idValue
        bvid = c.flexString(forKey: .bvid)
        cid = c.flexInt64(forKey: .cid)
        goto = c.flexString(forKey: .goto)
        struct Reason: Decodable { let content: String? }
        reason = (try? c.decode(Reason.self, forKey: .reason))?.content
        title = c.flexString(forKey: .title)
        cover = c.flexString(forKey: .cover, default: c.flexString(forKey: .coverURL))
        durationRaw = c.flexString(forKey: .duration)
        duration = c.flexInt(forKey: .duration)
        pubdate = c.flexInt64(forKey: .pubdate)
        if let stat = try? c.nestedContainer(keyedBy: StatKeys.self, forKey: .stat) {
            playCount = stat.flexInt64(forKey: .view)
            danmakuCount = stat.flexInt64(forKey: .danmaku)
        } else {
            playCount = 0
            danmakuCount = 0
        }
        if let owner = try? c.nestedContainer(keyedBy: OwnerKeys.self, forKey: c.contains(.owner) ? .owner : .author) {
            authorName = owner.flexString(forKey: .name)
            authorMid = owner.flexInt64(forKey: .mid)
            authorFace = owner.flexString(forKey: .face)
        } else {
            authorName = ""
            authorMid = 0
            authorFace = ""
        }
    }

    var card: VideoCard {
        VideoCard(
            id: bvid,
            title: title,
            coverURL: httpsURL(cover),
            authorName: authorName,
            authorAvatarURL: httpsURL(authorFace),
            durationText: TextFormat.durationText(seconds: duration, raw: durationRaw),
            playCountText: TextFormat.count(playCount),
            danmakuCountText: TextFormat.count(danmakuCount),
            publishText: TextFormat.relativeTime(pubdate), reason: reason, aid: avId, authorMid: authorMid
        )
    }
}

// MARK: - 视频详情

struct ViewDTO: Decodable {
    let bvid: String
    let aid: Int64
    let cid: Int64
    let title: String
    let desc: String
    let cover: String
    let pubdate: Int64
    let duration: Int
    let authorName: String
    let authorMid: Int64
    let authorFace: String
    let playCount: Int64
    let danmakuCount: Int64
    let copyright: Int
    let likeCount: Int64
    let coinCount: Int64
    let favoriteCount: Int64
    let season: VideoQueue?
    let pages: [PageDTO]

    enum CodingKeys: String, CodingKey {
        case bvid, aid, cid, title, desc, pubdate, duration, pages, copyright, ugc_season
        case cover = "pic"
        case owner, stat
    }

    enum StatKeys: String, CodingKey {
        case view, danmaku, like, coin
        case favorite = "favorite"
    }

    enum OwnerKeys: String, CodingKey {
        case name, face, mid
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        season = try? c.decode(SeasonDTO.self, forKey: .ugc_season).queue
        bvid = c.flexString(forKey: .bvid)
        aid = c.flexInt64(forKey: .aid)
        cid = c.flexInt64(forKey: .cid)
        title = c.flexString(forKey: .title)
        desc = c.flexString(forKey: .desc)
        cover = c.flexString(forKey: .cover)
        pubdate = c.flexInt64(forKey: .pubdate)
        duration = c.flexInt(forKey: .duration)
        copyright = c.flexInt(forKey: .copyright)
        pages = (try? c.decode([PageDTO].self, forKey: .pages)) ?? []
        if let stat = try? c.nestedContainer(keyedBy: StatKeys.self, forKey: .stat) {
            playCount = stat.flexInt64(forKey: .view)
            danmakuCount = stat.flexInt64(forKey: .danmaku)
            likeCount = stat.flexInt64(forKey: .like)
            coinCount = stat.flexInt64(forKey: .coin)
            favoriteCount = stat.flexInt64(forKey: .favorite)
        } else {
            playCount = 0
            danmakuCount = 0
            likeCount = 0
            coinCount = 0
            favoriteCount = 0
        }
        if let owner = try? c.nestedContainer(keyedBy: OwnerKeys.self, forKey: .owner) {
            authorName = owner.flexString(forKey: .name)
            authorMid = owner.flexInt64(forKey: .mid)
            authorFace = owner.flexString(forKey: .face)
        } else {
            authorName = ""
            authorMid = 0
            authorFace = ""
        }
    }

    var detail: VideoDetail {
        VideoDetail(
            bvid: bvid,
            aid: aid,
            title: title,
            description: desc,
            coverURL: httpsURL(cover),
            authorName: authorName,
            authorAvatarURL: httpsURL(authorFace),
            authorMid: authorMid,
            playCountText: TextFormat.count(playCount),
            danmakuCountText: TextFormat.count(danmakuCount),
            likeCountText: TextFormat.count(likeCount),
            coinCountText: TextFormat.count(coinCount),
            favoriteCountText: TextFormat.count(favoriteCount),
            publishTimeText: TextFormat.dateText(pubdate),
            durationSeconds: duration,
            pages: pages.map {
                VideoPage(id: $0.cid, index: $0.page, title: $0.part, durationSeconds: $0.duration)
            },
            likeCount: likeCount, coinCount: coinCount, coinLimit: copyright == 1 ? 2 : 1, season: season
        )
    }
}

struct PageDTO: Decodable {
    let cid: Int64
    let page: Int
    let part: String
    let duration: Int

    enum CodingKeys: String, CodingKey {
        case cid, page, part, duration
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cid = c.flexInt64(forKey: .cid)
        page = c.flexInt(forKey: .page)
        part = c.flexString(forKey: .part)
        duration = c.flexInt(forKey: .duration)
    }
}

// MARK: - 取流

struct PlayInfoDTO: Decodable {
    let quality: Int
    let acceptQuality: [Int]
    let acceptDescription: [String]
    let dash: DashDTO?
    let durl: [DurlDTO]?
    private let formats: [Format]

    private struct Format: Decodable {
        let quality: Int
        let vip, login: Bool
        enum Key: CodingKey { case quality, need_vip, need_login }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            quality = c.flexInt(forKey: .quality)
            vip = c.flexBool(forKey: .need_vip)
            login = c.flexBool(forKey: .need_login)
        }
    }

    enum CodingKeys: String, CodingKey {
        case quality, dash, durl
        case acceptQuality = "accept_quality"
        case acceptDescription = "accept_description"
        case formats = "support_formats"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        quality = c.flexInt(forKey: .quality)
        // accept_quality 数组元素可能为 int 或字符串
        if let ints = try? c.decode([Int].self, forKey: .acceptQuality) {
            acceptQuality = ints
        } else if let strs = try? c.decode([String].self, forKey: .acceptQuality) {
            acceptQuality = strs.compactMap(Int.init)
        } else {
            acceptQuality = []
        }
        acceptDescription = (try? c.decode([String].self, forKey: .acceptDescription)) ?? []
        formats = (try? c.decode([Format].self, forKey: .formats)) ?? []
        dash = try? c.decode(DashDTO.self, forKey: .dash)
        durl = try? c.decode([DurlDTO].self, forKey: .durl)
    }

    func menuOptions(playable: Set<Int>, dash: Bool, user: BiliUser?) -> [VideoQuality] {
        zip(acceptQuality, acceptDescription).map { id, label in
            // accept_quality describes the video. DASH tracks describe this session's access.
            // An MP4 response only contains one rendition, so absence there proves nothing.
            let format = formats.first { $0.quality == id }
            let restriction: VideoQuality.Restriction?
            if playable.contains(id) {
                restriction = nil
            } else if user?.vipStatus != true && (format?.vip == true || (dash && id > 80)) {
                restriction = .premium
            } else if user == nil && (format?.login == true || (dash && id >= 64)) {
                restriction = .signIn
            } else {
                restriction = dash ? .unavailable : nil
            }
            return VideoQuality(id: id, label: label, restriction: restriction)
        }
    }
}

struct DashDTO: Decodable {
    let video: [DashItemDTO]
    let audio: [DashItemDTO]

    enum CodingKeys: String, CodingKey {
        case video, audio
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        video = (try? c.decode([DashItemDTO].self, forKey: .video)) ?? []
        audio = (try? c.decode([DashItemDTO].self, forKey: .audio)) ?? []
    }
}

// A track's mirrors are signed independently. Keep each full URL intact and
// prefer standard HTTPS endpoints over edge nodes on custom TLS ports.
func playbackURLs(primary: String, backups: [String]) -> [URL] {
    var seen = Set<URL>()
    let urls = ([primary] + backups).compactMap(httpsURL).filter {
        $0.scheme == "https" && $0.host?.isEmpty == false && $0.user == nil && $0.password == nil
            && seen.insert($0).inserted
    }
    return urls.filter { ($0.port ?? 443) == 443 } + urls.filter { ($0.port ?? 443) != 443 }
}

struct DashItemDTO: Decodable {
    let id: Int
    let urls: [URL]
    let bandwidth: Int
    let codecs: String
    let width: Int
    let height: Int

    enum CodingKeys: String, CodingKey {
        case id, bandwidth, codecs, width, height
        case baseUrlSnake = "base_url"
        case baseUrlCamel = "baseUrl"
        case backupSnake = "backup_url"
        case backupCamel = "backupUrl"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexInt(forKey: .id)
        // 返回里 snake/camel 两套键都可能出现，都试
        let snake = c.flexString(forKey: .baseUrlSnake)
        let primary = snake.isEmpty ? c.flexString(forKey: .baseUrlCamel) : snake
        let backups = (try? c.decode([String].self, forKey: .backupSnake)) ?? []
        let camel = (try? c.decode([String].self, forKey: .backupCamel)) ?? []
        urls = playbackURLs(primary: primary, backups: backups + camel)
        bandwidth = c.flexInt(forKey: .bandwidth)
        codecs = c.flexString(forKey: .codecs)
        width = c.flexInt(forKey: .width)
        height = c.flexInt(forKey: .height)
    }
}

struct DurlDTO: Decodable {
    let urls: [URL]
    let size: Int

    enum CodingKeys: String, CodingKey {
        case url, size, length
        case backupSnake = "backup_url"
        case backupCamel = "backupUrl"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let backups = (try? c.decode([String].self, forKey: .backupSnake)) ?? []
        let camel = (try? c.decode([String].self, forKey: .backupCamel)) ?? []
        urls = playbackURLs(primary: c.flexString(forKey: .url), backups: backups + camel)
        size = c.flexInt(forKey: .size)
    }
}

// MARK: - 评论

struct ReplyListDTO: Decodable {
    let page: ReplyPageDTO?
    let replies: [ReplyDTO]

    enum CodingKeys: String, CodingKey {
        case page, replies
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        page = try? c.decode(ReplyPageDTO.self, forKey: .page)
        replies = (try? c.decode([ReplyDTO].self, forKey: .replies)) ?? []
    }
}

struct ReplyPageDTO: Decodable {
    let num: Int
    let size: Int
    let count: Int

    enum CodingKeys: String, CodingKey {
        case num, size, count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        num = c.flexInt(forKey: .num)
        size = c.flexInt(forKey: .size)
        count = c.flexInt(forKey: .count)
    }
}

struct ReplyDTO: Decodable {
    let mid: Int64
    let liked: Bool
    let rpid: Int64
    let userName: String
    let avatar: String
    let level: Int
    let message: String
    let likeCount: Int
    let replyCount: Int
    let ctime: Int64
    let location: String?

    enum CodingKeys: String, CodingKey {
        case mid, action, rpid, member, content, like, rcount, ctime
        case replyControl = "reply_control"
    }

    enum MemberKeys: String, CodingKey {
        case mid, avatar
        case uname
        case levelInfo = "level_info"
    }

    enum LevelKeys: String, CodingKey {
        case currentLevel = "current_level"
    }

    enum ContentKeys: String, CodingKey {
        case message
    }

    enum ControlKeys: String, CodingKey {
        case location
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let profile = try? c.nestedContainer(keyedBy: MemberKeys.self, forKey: .member)
        mid = c.flexInt64(forKey: .mid, default: profile?.flexInt64(forKey: .mid) ?? 0)
        liked = c.flexInt(forKey: .action) == 1
        rpid = c.flexInt64(forKey: .rpid)
        likeCount = c.flexInt(forKey: .like)
        replyCount = c.flexInt(forKey: .rcount)
        ctime = c.flexInt64(forKey: .ctime)
        if let member = profile {
            userName = member.flexString(forKey: .uname)
            avatar = member.flexString(forKey: .avatar)
            if let lv = try? member.nestedContainer(keyedBy: LevelKeys.self, forKey: .levelInfo) {
                level = lv.flexInt(forKey: .currentLevel)
            } else {
                level = 0
            }
        } else {
            userName = ""
            avatar = ""
            level = 0
        }
        if let content = try? c.nestedContainer(keyedBy: ContentKeys.self, forKey: .content) {
            message = content.flexString(forKey: .message)
        } else {
            message = ""
        }
        if let control = try? c.nestedContainer(keyedBy: ControlKeys.self, forKey: .replyControl) {
            let loc = control.flexString(forKey: .location)
            location = loc.isEmpty ? nil : loc
        } else {
            location = nil
        }
    }

    var comment: Comment {
        Comment(
            id: rpid,
            user: CommentUser(
                name: userName,
                avatarURL: httpsURL(avatar),
                level: level, mid: mid
            ),
            content: message,
            likeCount: likeCount,
            replyCount: replyCount,
            publishTimeText: TextFormat.dateText(ctime),
            location: location, liked: liked
        )
    }
}
