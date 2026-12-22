import Foundation

public enum InboxCategory: String, CaseIterable, CodingKey, Sendable {
    case reply, at, like, chat
    case system = "sys_msg"
}

public enum NoticeCursor: Equatable, Sendable {
    case feed(id: Int64, time: Int64)
    case system(String)
}

private func messageLink(_ value: String) -> URL? {
    guard let url = httpsURL(value), url.scheme == "https", let host = url.host?.lowercased(),
          url.user == nil, url.password == nil, url.port == nil,
          host == "bilibili.com" || host.hasSuffix(".bilibili.com") || host == "b23.tv" else { return nil }
    return url
}

public struct InboxNotice: Identifiable, Decodable, Sendable {
    public let id: Int64
    public let author: MomentAuthor
    public let count: Int
    public let date: Date
    public let text: String
    public let quote: String
    public let source: String
    public let link: URL?

    private enum Key: CodingKey {
        case id, user, users, counts, item, reply_time, at_time, like_time
        case mid, avatar, nickname, source_content, message, target_reply_content, root_reply_content
        case title, desc, uri
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt64(forKey: .id)
        count = max(1, c.flexInt(forKey: .counts))
        let timestamp = c.flexDouble(forKey: .reply_time,
            default: c.flexDouble(forKey: .at_time, default: c.flexDouble(forKey: .like_time)))
        date = Date(timeIntervalSince1970: timestamp)
        var users = try? c.nestedUnkeyedContainer(forKey: .users)
        let user = (try? c.nestedContainer(keyedBy: Key.self, forKey: .user))
            ?? (try? users?.nestedContainer(keyedBy: Key.self))
        author = MomentAuthor(id: user?.flexInt64(forKey: .mid) ?? 0,
                              name: user?.flexString(forKey: .nickname, default: "B 站用户") ?? "B 站用户",
                              avatar: httpsURL(user?.flexString(forKey: .avatar) ?? ""))
        let item = try? c.nestedContainer(keyedBy: Key.self, forKey: .item)
        func first(_ keys: Key...) -> String {
            keys.lazy.compactMap { item?.flexString(forKey: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? ""
        }
        text = first(.source_content, .message)
        quote = first(.target_reply_content, .root_reply_content)
        source = first(.title, .desc)
        link = messageLink(first(.uri))
    }

    fileprivate init(system row: SystemNotification, formatter: DateFormatter) {
        id = row.id
        author = MomentAuthor(id: 0, name: row.title, avatar: nil)
        date = formatter.date(from: row.time) ?? Date(timeIntervalSince1970: 0)
        count = 1
        quote = ""
        // The service inserts links as #{caption}{"url"}. Keep the label even for non-Bilibili links.
        let markup = #"#\{([^{}]+)\}\{"([^"]+)"\}"#
        text = row.content.replacingOccurrences(of: markup, with: "$1", options: .regularExpression)
        source = "查看详情"
        if let url = messageLink(row.link) {
            link = url
        } else if let range = row.content.range(of: markup, options: .regularExpression) {
            let raw = String(row.content[range]).replacingOccurrences(of: markup, with: "$2", options: .regularExpression)
            link = messageLink(raw)
        } else { link = nil }
    }
}

private struct SystemNotification: Decodable {
    let id: Int64
    let title, content, time, link, cursor: String
    private enum Key: CodingKey { case id, title, content, time_at, card_link, cursor_str, cursor }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt64(forKey: .id)
        title = c.flexString(forKey: .title, default: "系统通知")
        content = c.flexString(forKey: .content)
        time = c.flexString(forKey: .time_at)
        link = c.flexString(forKey: .card_link)
        cursor = c.flexString(forKey: .cursor_str, default: c.flexString(forKey: .cursor))
    }
}

public struct NoticePage: Decodable, Sendable {
    public let notices: [InboxNotice]
    public let next: NoticeCursor?

    private enum Key: CodingKey { case latest, total, items, cursor, system_notify_list }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        if c.contains(.system_notify_list) {
            let rows = try c.decodeIfPresent([SystemNotification].self, forKey: .system_notify_list) ?? []
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            var seen = Set<Int64>()
            notices = rows.filter { $0.id > 0 && seen.insert($0.id).inserted }
                .map { InboxNotice(system: $0, formatter: formatter) }
            if let cursor = rows.last?.cursor, rows.count == 20, !cursor.isEmpty {
                next = .system(cursor)
            } else { next = nil }
            return
        }
        // Likes separate new activity from the paged history. Their first rows can overlap.
        let latest = try c.decodeIfPresent(Batch.self, forKey: .latest)
        let total = try c.decodeIfPresent(Batch.self, forKey: .total) ?? Batch(from: decoder)
        guard latest != nil || c.contains(.total) || c.contains(.items) || c.contains(.cursor) else {
            throw BiliError.decode("消息列表缺失")
        }
        var seen = Set<Int64>()
        notices = ((latest?.items ?? []) + (total.items ?? [])).compactMap { $0 }
            .filter { $0.id > 0 && seen.insert($0.id).inserted }
        if let cursor = total.cursor, !cursor.isEnd, cursor.id > 0, cursor.time > 0 {
            next = .feed(id: cursor.id, time: cursor.time)
        } else { next = nil }
    }

    private struct Batch: Decodable {
        let items: [InboxNotice?]?
        let cursor: Cursor?
        struct Cursor: Decodable {
            let id: Int64
            let time: Int64
            let isEnd: Bool
            private enum Key: CodingKey { case id, time, is_end }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Key.self)
                id = c.flexInt64(forKey: .id)
                time = c.flexInt64(forKey: .time)
                isEnd = c.flexBool(forKey: .is_end)
            }
        }
    }
}

extension BiliClient {
    static let inboxOrigin = "https://message.bilibili.com"
    static let inboxReferer = inboxOrigin + "/"

    func checkInboxAccount(_ account: Int64) throws {
        try Task.checkCancellation()
        guard account > 0, currentUser?.id == account else { throw BiliError.expired }
        if let uid = api.cookies.value("DedeUserID"), uid != String(account) { throw BiliError.expired }
    }

    public func notices(_ category: InboxCategory, after cursor: NoticeCursor? = nil,
                        account: Int64) async throws -> NoticePage {
        try checkInboxAccount(account)
        guard category != .chat else { throw BiliError.decode("请打开私信列表") }
        let page: NoticePage
        if category == .system {
            var params = ["data_type": "1", "page_size": "20"]
            if case .system(let offset) = cursor { params["cursor"] = offset }
            page = try await api.getJSON(NoticePage.self, path: "/x/sys-msg/query_user_notify",
                                         params: params, base: Self.inboxOrigin, referer: Self.inboxReferer)
        } else {
            var params = ["platform": "web", "build": "0", "mobi_app": "web"]
            if case .feed(let id, let time) = cursor {
                params["id"] = String(id)
                params[category.rawValue + "_time"] = String(time)
            }
            page = try await api.getJSON(NoticePage.self, path: "/x/msgfeed/" + category.rawValue,
                                         params: params, referer: Self.inboxReferer)
        }
        try checkInboxAccount(account)
        return page
    }
}
