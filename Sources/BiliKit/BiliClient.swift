import Foundation

/// B 站客户端门面：登录、推荐流、视频详情、取流、弹幕分段、评论、进度上报。
///
/// 线程安全：所有方法可从任意并发上下文调用（内部用锁串行化状态）。
/// Cookie 持久化在 UserDefaults（key 见 `CookieStore`）。
public final class BiliClient: @unchecked Sendable {

    public static let shared = BiliClient(persistent: ProcessInfo.processInfo.environment["BILISWIFT_EPHEMERAL"] != "1")

    /// 当前登录用户；nil 表示未登录。
    private var user: BiliUser?
    public var currentUser: BiliUser? { feedLock.withLock { user } }

    public var isLoggedIn: Bool { currentUser != nil }

    /// 网络层（cookie、WBI、请求）。
    let api: BiliHTTP

    /// 推荐流翻页游标（下一次请求用的 fresh_idx）。
    let feedLock = NSLock()
    var feedFreshIdx = 1

    /// 热门榜翻页游标（pn）。
    var hotFeedPage = 1

    init(persistent: Bool = true, configuration: URLSessionConfiguration = .ephemeral) {
        api = BiliHTTP(persistent: persistent, configuration: configuration)
    }

    func setCurrentUser(_ user: BiliUser?) {
        feedLock.withLock { self.user = user }
    }

    /// 取本次推荐流请求用的 fresh_idx（refresh 时重置游标）。
    func feedIndexForRequest(refresh: Bool) -> Int {
        feedLock.lock()
        defer { feedLock.unlock() }
        if refresh { feedFreshIdx = 1 }
        return feedFreshIdx
    }

    /// 请求成功后推进游标。
    func advanceFeed(from used: Int) {
        feedLock.lock()
        defer { feedLock.unlock() }
        feedFreshIdx = used + 1
    }
}
