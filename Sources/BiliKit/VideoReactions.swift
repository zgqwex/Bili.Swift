import Combine
import Foundation

struct ArchiveRelation: Decodable, Equatable {
    var liked: Bool
    var coins: Int

    private enum CodingKeys: String, CodingKey { case like, coin }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let flag = try? values.decode(Bool.self, forKey: .like) {
            liked = flag
        } else {
            let number = values.flexInt(forKey: .like, default: -1)
            guard number == 0 || number == 1 else { throw BiliError.decode("无法确认点赞状态") }
            liked = number == 1
        }
        coins = values.flexInt(forKey: .coin, default: -1)
        guard (0...2).contains(coins) else { throw BiliError.decode("无法确认已投硬币数") }
    }
}

/// One signed-in account and one archive. All parts share the same reactions.
@MainActor
public final class VideoReactions: ObservableObject {
    private let client: BiliClient
    private let account: Int64?
    private var video: VideoDetail?
    private var initial: ArchiveRelation?
    @Published private var relation: ArchiveRelation?
    @Published public private(set) var pending = false
    @Published public private(set) var readError: String?
    @Published public private(set) var actionError: String?

    public init(client: BiliClient = .shared) {
        self.client = client
        account = client.currentUser?.id
    }

    public var ready: Bool { relation != nil && account != nil && account == client.currentUser?.id }
    public var liked: Bool { relation?.liked == true }
    public var coins: Int { relation?.coins ?? 0 }
    public var remaining: Int {
        guard ready, let video, account != video.authorMid else { return 0 }
        return max(0, video.coinLimit - coins)
    }
    public var likeCount: String? {
        guard let video, let initial, let relation else { return nil }
        let delta: Int64 = initial.liked == relation.liked ? 0 : (relation.liked ? 1 : -1)
        return TextFormat.count(max(0, video.likeCount + delta))
    }
    public var coinCount: String? {
        guard let video, let initial, let relation else { return nil }
        return TextFormat.count(max(0, video.coinCount + Int64(relation.coins - initial.coins)))
    }

    public func load(_ video: VideoDetail) async {
        guard !pending, let account, client.currentUser?.id == account else { return }
        pending = true
        defer { pending = false }
        if self.video?.aid != video.aid { initial = nil }
        self.video = video
        await refresh(video, account: account)
    }

    private func refresh(_ video: VideoDetail, account: Int64) async {
        readError = nil
        relation = nil
        do {
            let result = try await client.api.getJSON(ArchiveRelation.self,
                path: "/x/web-interface/archive/relation", params: ["aid": String(video.aid)],
                referer: VideoLink.url(for: video.bvid).absoluteString)
            guard client.currentUser?.id == account, !Task.isCancelled else { return }
            if initial == nil { initial = result }
            relation = result
        } catch {
            readError = error.localizedDescription
        }
    }

    public func setLiked(_ liked: Bool) async {
        guard var next = relation, next.liked != liked else { return }
        next.liked = liked
        await submit("/x/web-interface/archive/like", fields: ["like": liked ? "1" : "2"], next: next)
    }

    public func sendCoins(_ count: Int, alsoLike: Bool = false) async {
        guard var next = relation, count > 0, count <= remaining else { return }
        next.coins += count
        if alsoLike { next.liked = true }
        await submit("/x/web-interface/coin/add",
                     fields: ["multiply": String(count), "select_like": alsoLike ? "1" : "0"], next: next)
    }

    public func triple() async {
        guard !pending, remaining > 0, let video, let account else { return }
        pending = true
        actionError = nil
        defer { pending = false }
        do {
            try await client.postAuthenticated("/x/web-interface/archive/like/triple",
                fields: ["aid": String(video.aid)], account: account,
                referer: VideoLink.url(for: video.bvid).absoluteString)
        } catch { actionError = error.localizedDescription }
        await refresh(video, account: account)
    }

    private func submit(_ path: String, fields: [String: String], next: ArchiveRelation) async {
        guard !pending, ready, let account, let video, video.aid > 0 else { return }
        pending = true
        defer { pending = false }
        actionError = nil
        var form = fields
        form["aid"] = String(video.aid)
        do {
            try await client.postAuthenticated(path, fields: form, account: account,
                referer: VideoLink.url(for: video.bvid).absoluteString)
            guard client.currentUser?.id == account else { return }
            relation = next
        } catch {
            guard client.currentUser?.id == account else { return }
            actionError = error.localizedDescription
            // A lost POST response may still mean the coins were spent. Read
            // the account again before enabling controls. Never repeat the POST.
            await refresh(video, account: account)
        }
    }

    public func dismissError() { actionError = nil }
}
