import Combine
import Foundation

/// Totals come from the signed-in user's navigation bar, never from a paged list.
public struct AccountCounts: Decodable, Equatable, Sendable {
    public let moments: Int64
    public let following: Int64
    public let fans: Int64

    private enum Key: String, CodingKey {
        case moments = "dynamic_count", following, fans = "follower"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        moments = c.flexInt64(forKey: .moments, default: -1)
        following = c.flexInt64(forKey: .following, default: -1)
        fans = c.flexInt64(forKey: .fans, default: -1)
        guard moments >= 0, following >= 0, fans >= 0 else {
            throw BiliError.decode("账号统计不完整")
        }
    }
}

struct MessageUnread: Decodable, Sendable {
    let counts: [InboxCategory: Int]
    var hasUnread: Bool { counts.values.contains { $0 > 0 } }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: InboxCategory.self)
        var result: [InboxCategory: Int] = [:]
        for key in InboxCategory.allCases {
            let value = c.flexInt(forKey: key, default: -1)
            if value >= 0 { result[key] = value }
        }
        guard !result.isEmpty else { throw BiliError.decode("缺少未读消息状态") }
        counts = result
    }
}

/// Owned by one login session. Dismissing the popover keeps its last successful values.
@MainActor
public final class AccountOverview: ObservableObject {
    @Published public private(set) var bio: String?
    @Published public private(set) var counts: AccountCounts?
    @Published public private(set) var countsUnavailable = false
    @Published public private(set) var unread: [InboxCategory: Int] = [:]
    public var hasUnread: Bool { unread.values.contains { $0 > 0 } }

    private let client: BiliClient
    private let account: Int64?
    private var unreadRequest = UUID()
    private var countsRequest = UUID()
    private var loadingBio = false

    public init(client: BiliClient = .shared) {
        self.client = client
        account = client.currentUser?.id
    }

    private var active: Bool {
        !Task.isCancelled && account != nil && client.currentUser?.id == account
    }

    public func refresh(includeCounts: Bool) async {
        guard active else { return }
        async let profile: Void = loadBio()
        async let unread: Void = refreshUnread()
        if includeCounts { await refreshCounts() }
        _ = await (profile, unread)
    }

    private func loadBio() async {
        guard let account, active, bio == nil, !loadingBio else { return }
        loadingBio = true
        defer { loadingBio = false }
        let profile = try? await client.creatorProfile(mid: account)
        if active { bio = profile?.bio }
    }

    public func refreshCounts() async {
        guard active else { return }
        let id = UUID()
        countsRequest = id
        countsUnavailable = false
        do {
            let result = try await client.api.getJSON(AccountCounts.self,
                path: "/x/web-interface/nav/stat", timeout: 6)
            guard active, countsRequest == id else { return }
            counts = result
        } catch {
            guard active, countsRequest == id else { return }
            countsUnavailable = true
        }
    }

    public func refreshUnread() async {
        guard active else { return }
        let id = UUID()
        unreadRequest = id
        let result = try? await client.api.getJSON(MessageUnread.self,
            path: "/x/msgfeed/unread", referer: BiliClient.inboxReferer, timeout: 6)
        guard active, unreadRequest == id, let result else { return }
        unread = result.counts
    }
}
