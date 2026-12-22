import Foundation

public struct ChatMessage: Identifiable, Sendable, Decodable {
    // Sequence numbers are local to a single conversation and are also used for paging and receipts.
    public let id: Int64
    public let sender: Int64
    public let recipient: Int64
    public let date: Date
    public let text: String
    public let image: URL?

    private enum Key: CodingKey {
        case msg_seqno, msg_type, sender_uid, receiver_id, timestamp, content
    }
    private struct Payload: Decodable {
        let content: String?
        let title: String?
        let text: String?
        let url: String?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt64(forKey: .msg_seqno)
        sender = c.flexInt64(forKey: .sender_uid)
        recipient = c.flexInt64(forKey: .receiver_id)
        date = Date(timeIntervalSince1970: c.flexDouble(forKey: .timestamp))
        let raw = c.flexString(forKey: .content)
        let payload = (try? JSONDecoder().decode(Payload.self, from: Data(raw.utf8)))
            ?? (try? c.decode(Payload.self, forKey: .content))
        let kind = c.flexInt(forKey: .msg_type)
        if kind == 2, let url = httpsURL(payload?.url ?? ""), url.scheme == "https",
           let host = url.host?.lowercased(), host.hasSuffix(".hdslb.com") || host.hasSuffix(".biliimg.com") {
            image = url
        } else { image = nil }
        switch kind {
        case 1: text = payload?.content ?? (raw.isEmpty ? "[文字消息]" : raw)
        case 2: text = "[图片]"
        case 5: text = "已撤回一条消息"
        default:
            text = [payload?.title, payload?.text, payload?.content].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: "\n").nonEmpty ?? "[请在网页版查看此消息]"
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

public struct ChatSession: Identifiable, Sendable, Decodable {
    public let id: Int64
    public internal(set) var author: MomentAuthor
    public let unread: Int
    public let last: ChatMessage?
    fileprivate let timestamp: Int64
    fileprivate let direct: Bool
    private enum Key: CodingKey {
        case talker_id, unread_count, last_msg, session_ts, session_type, system_msg_type, account_info, name, pic_url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.flexInt64(forKey: .talker_id)
        unread = max(0, c.flexInt(forKey: .unread_count))
        timestamp = c.flexInt64(forKey: .session_ts)
        direct = c.flexInt(forKey: .session_type, default: 1) == 1 && c.flexInt(forKey: .system_msg_type) == 0
        last = try? c.decode(ChatMessage.self, forKey: .last_msg)
        let info = try? c.nestedContainer(keyedBy: Key.self, forKey: .account_info)
        author = MomentAuthor(id: id, name: info?.flexString(forKey: .name).nonEmpty ?? "UID \(id)",
                              avatar: httpsURL(info?.flexString(forKey: .pic_url) ?? ""))
    }
}

public struct ChatSessionPage: Sendable, Decodable {
    public internal(set) var sessions: [ChatSession]
    public let next: Int64?

    private enum Key: CodingKey { case session_list, has_more }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let rows = try c.decodeIfPresent([ChatSession?].self, forKey: .session_list)?.compactMap { $0 } ?? []
        // The offset belongs to the raw page, even if its last row is a system session.
        let end = rows.last?.timestamp ?? 0
        next = c.flexBool(forKey: .has_more) && end > 0 ? end : nil
        var seen = Set<Int64>()
        sessions = rows.filter { $0.direct && $0.id > 0 && $0.last != nil && seen.insert($0.id).inserted }
    }
}

public struct ChatHistory: Decodable, Sendable {
    public internal(set) var messages: [ChatMessage]
    public let before: Int64?

    private enum Key: CodingKey { case messages, has_more }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let rows = try c.decodeIfPresent([ChatMessage?].self, forKey: .messages) ?? []
        var seen = Set<Int64>()
        messages = rows.compactMap { $0 }.filter { $0.id > 0 && seen.insert($0.id).inserted }.sorted { $0.id < $1.id }
        before = c.flexBool(forKey: .has_more) ? messages.first?.id : nil
    }
}

extension BiliClient {
    static let chatBase = "https://api.vc.bilibili.com"

    public func chatSessions(before: Int64? = nil, account: Int64) async throws -> ChatSessionPage {
        try checkInboxAccount(account)
        let params = ["session_type": "1", "group_fold": "1", "unfollow_fold": "0",
                      "sort_rule": "2", "end_ts": String(before ?? 0)]
        var page = try await api.getJSON(ChatSessionPage.self, path: "/session_svr/v1/session_svr/get_sessions",
                                         params: params, base: Self.chatBase, referer: Self.inboxReferer)
        try checkInboxAccount(account)
        page.sessions.removeAll { $0.id == account }
        let ids = page.sessions.map { String($0.id) }.joined(separator: ",")
        if !ids.isEmpty, let authors = try? await api.getJSON([MomentAuthor].self,
            path: "/account/v1/user/cards", params: ["uids": ids], base: Self.chatBase, referer: Self.inboxReferer) {
            for i in page.sessions.indices {
                let id = page.sessions[i].id
                if let user = authors.first(where: { $0.id == id && !$0.name.isEmpty }) {
                    page.sessions[i].author = user
                }
            }
        }
        try checkInboxAccount(account)
        return page
    }

    private func checkChat(_ peer: Int64, account: Int64) throws {
        try checkInboxAccount(account)
        guard peer > 0, peer != account else { throw BiliError.decode("无效的会话对象") }
    }

    public func chatHistory(with peer: Int64, before: Int64? = nil, account: Int64) async throws -> ChatHistory {
        try checkChat(peer, account: account)
        var params = ["session_type": "1", "talker_id": String(peer), "size": "30", "sender_device_id": "1"]
        if let before { params["end_seqno"] = String(before) }
        var page = try await api.getJSON(ChatHistory.self, path: "/svr_sync/v1/svr_sync/fetch_session_msgs",
                                         params: params, base: Self.chatBase, referer: Self.inboxReferer)
        try checkInboxAccount(account)
        page.messages.removeAll {
            !(($0.sender == account && $0.recipient == peer) || ($0.sender == peer && $0.recipient == account))
        }
        return page
    }

    public func readChat(with peer: Int64, through sequence: Int64, account: Int64) async throws {
        try checkChat(peer, account: account)
        guard sequence > 0 else { throw BiliError.decode("缺少已读位置") }
        try await postAuthenticated("/session_svr/v1/session_svr/update_ack",
            fields: ["talker_id": String(peer), "session_type": "1", "ack_seqno": String(sequence)],
            account: account, chat: true)
    }

    public func sendChat(_ message: String, to peer: Int64, account: Int64) async throws {
        try checkChat(peer, account: account)
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty && text.count <= 500 else { throw BiliError.decode("请填写 1 至 500 字私信") }
        let content = try JSONEncoder().encode(["content": text])
        let fields = [
            "msg[sender_uid]": String(account), "msg[receiver_id]": String(peer), "msg[receiver_type]": "1",
            "msg[msg_type]": "1", "msg[msg_status]": "0", "msg[receiver_device_id]": "1",
            "msg[content]": String(decoding: content, as: UTF8.self), "msg[new_face_version]": "1",
            "msg[timestamp]": String(Int(Date().timeIntervalSince1970)), "msg[dev_id]": "0",
            "build": "0", "mobi_app": "web"
        ]
        try await postAuthenticated("/web_im/v1/web_im/send_msg", fields: fields,
                                    account: account, chat: true)
    }
}
