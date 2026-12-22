import Foundation

// MARK: - 用户与登录

public struct BiliUser: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let name: String
    public let avatarURL: URL?
    public let level: Int
    public let vipStatus: Bool

    public init(id: Int64, name: String, avatarURL: URL?, level: Int, vipStatus: Bool) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.level = level
        self.vipStatus = vipStatus
    }
}

public struct QRLoginSession: Sendable {
    /// 二维码内容（编码成 QR 图案给用户扫）
    public let url: String
    public let qrcodeKey: String

    public init(url: String, qrcodeKey: String) {
        self.url = url
        self.qrcodeKey = qrcodeKey
    }
}

public enum QRLoginState: Sendable, Equatable {
    /// 86101 等待扫码
    case waiting
    /// 86090 已扫码，等待手机确认
    case scanned
    /// 0 登录成功（cookie 已写入）
    case confirmed
    /// 86038 二维码过期
    case expired
}

// MARK: - 视频

public struct VideoCard: Identifiable, Hashable, Sendable, Codable {
    /// BV 号。观看历史中的番剧用 ep 加剧集编号。
    public let id: String
    public let title: String
    public let coverURL: URL?
    public let authorName: String
    public let authorAvatarURL: URL?
    /// "12:34"
    public let durationText: String
    /// "12.5万"
    public let playCountText: String
    public let danmakuCountText: String
    /// 相对发布时间，如 "8小时前"（可为空）
    public let publishText: String
    public let reason: String?
    public let aid: Int64?
    public let authorMid: Int64?

    public var episodeURL: URL? {
        guard id.hasPrefix("ep"), let episode = Int64(id.dropFirst(2)), episode > 0 else { return nil }
        return URL(string: "https://www.bilibili.com/bangumi/play/ep\(episode)")
    }

    public init(
        id: String, title: String, coverURL: URL?,
        authorName: String, authorAvatarURL: URL?,
        durationText: String, playCountText: String, danmakuCountText: String,
        publishText: String = "", reason: String? = nil, aid: Int64? = nil, authorMid: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.coverURL = coverURL
        self.authorName = authorName
        self.authorAvatarURL = authorAvatarURL
        self.durationText = durationText
        self.playCountText = playCountText
        self.danmakuCountText = danmakuCountText
        self.publishText = publishText
        self.reason = reason
        self.authorMid = authorMid.flatMap { $0 > 0 ? $0 : nil }
        self.aid = aid.flatMap { $0 > 0 ? $0 : nil }
    }
}

public struct VideoPage: Identifiable, Hashable, Sendable {
    /// cid
    public let id: Int64
    public let index: Int
    public let title: String
    public let durationSeconds: Int

    public init(id: Int64, index: Int, title: String, durationSeconds: Int) {
        self.id = id
        self.index = index
        self.title = title
        self.durationSeconds = durationSeconds
    }
}

public struct VideoDetail: Sendable {
    public let bvid: String
    public let aid: Int64
    public let title: String
    public let description: String
    public let coverURL: URL?
    public let authorName: String
    public let authorAvatarURL: URL?
    public let authorMid: Int64
    public let playCountText: String
    public let danmakuCountText: String
    public let likeCount: Int64
    public let coinCount: Int64
    public let coinLimit: Int
    public let likeCountText: String
    public let coinCountText: String
    public let favoriteCountText: String
    public let publishTimeText: String
    public let durationSeconds: Int
    public let pages: [VideoPage]
    public let season: VideoQueue?

    public init(
        bvid: String, aid: Int64, title: String, description: String, coverURL: URL?,
        authorName: String, authorAvatarURL: URL?, authorMid: Int64,
        playCountText: String, danmakuCountText: String,
        likeCountText: String, coinCountText: String, favoriteCountText: String,
        publishTimeText: String, durationSeconds: Int, pages: [VideoPage],
        likeCount: Int64 = 0, coinCount: Int64 = 0, coinLimit: Int = 1, season: VideoQueue? = nil
    ) {
        self.bvid = bvid
        self.aid = aid
        self.title = title
        self.description = description
        self.coverURL = coverURL
        self.authorName = authorName
        self.authorAvatarURL = authorAvatarURL
        self.authorMid = authorMid
        self.playCountText = playCountText
        self.danmakuCountText = danmakuCountText
        self.likeCount = likeCount
        self.coinCount = coinCount
        self.coinLimit = coinLimit == 2 ? 2 : 1
        self.likeCountText = likeCountText
        self.coinCountText = coinCountText
        self.favoriteCountText = favoriteCountText
        self.publishTimeText = publishTimeText
        self.durationSeconds = durationSeconds
        self.pages = pages
        self.season = season
    }
}

// MARK: - 播放地址

public struct VideoQuality: Hashable, Sendable {
    public enum Restriction: String, Sendable {
        case premium = "大会员"
        case signIn = "请登录"
        case unavailable = "暂不可用"
    }

    /// qn，如 80
    public let id: Int
    /// "1080P"
    public let label: String

    public let restriction: Restriction?

    public init(id: Int, label: String, restriction: Restriction? = nil) {
        self.id = id
        self.label = label
        self.restriction = restriction
    }
}

public struct StreamURL: Hashable, Sendable {
    public let url: URL
    public let backupURLs: [URL]
    public let bandwidth: Int
    public let codecs: String?
    public let qualityID: Int
    public let qualityLabel: String
    public let width: Int
    public let height: Int

    public init(
        url: URL, backupURLs: [URL] = [], bandwidth: Int, codecs: String?,
        qualityID: Int, qualityLabel: String, width: Int, height: Int
    ) {
        self.url = url
        self.backupURLs = backupURLs
        self.bandwidth = bandwidth
        self.codecs = codecs
        self.qualityID = qualityID
        self.qualityLabel = qualityLabel
        self.width = width
        self.height = height
    }
}

public struct PlayInfo: Sendable {
    /// 视频流，按带宽降序（DASH）
    public let videoStreams: [StreamURL]
    /// 音频流，按带宽降序；无 DASH 音轨时为空
    public let audioStreams: [StreamURL]
    /// 可选画质
    public let qualities: [VideoQuality]

    public init(videoStreams: [StreamURL], audioStreams: [StreamURL], qualities: [VideoQuality]) {
        self.videoStreams = videoStreams
        self.audioStreams = audioStreams
        self.qualities = qualities
    }
}

// MARK: - 评论

public struct CommentUser: Hashable, Sendable {
    public let mid: Int64
    public let name: String
    public let avatarURL: URL?
    public let level: Int

    public init(name: String, avatarURL: URL?, level: Int, mid: Int64 = 0) {
        self.mid = mid
        self.name = name
        self.avatarURL = avatarURL
        self.level = level
    }
}

public struct Comment: Identifiable, Hashable, Sendable {
    public let id: Int64
    public let user: CommentUser
    public let content: String
    public let likeCount: Int
    public let liked: Bool
    public let replyCount: Int
    /// "2024-01-01"
    public let publishTimeText: String
    /// IP 属地，可为空
    public let location: String?

    public init(
        id: Int64, user: CommentUser, content: String,
        likeCount: Int, replyCount: Int, publishTimeText: String, location: String?, liked: Bool = false
    ) {
        self.id = id
        self.user = user
        self.content = content
        self.likeCount = likeCount
        self.replyCount = replyCount
        self.liked = liked
        self.publishTimeText = publishTimeText
        self.location = location
    }
}

public struct CommentPage: Sendable {
    public let comments: [Comment]
    public let page: Int
    public let hasNext: Bool

    public init(comments: [Comment], page: Int, hasNext: Bool) {
        self.comments = comments
        self.page = page
        self.hasNext = hasNext
    }
}

// MARK: - 错误

public enum BiliError: Error, LocalizedError, Sendable {
    case notLoggedIn
    case network(String)
    case api(code: Int, message: String)
    case decode(String)
    case expired

    public var errorDescription: String? {
        switch self {
        case .notLoggedIn: return "未登录"
        case .network(let m): return "网络错误：\(m)"
        case .api(let code, let message): return "接口错误 \(code)：\(message)"
        case .decode(let m): return "数据解析失败：\(m)"
        case .expired: return "登录已过期"
        }
    }
}
