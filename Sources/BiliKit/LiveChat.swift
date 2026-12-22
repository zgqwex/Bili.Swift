import Compression
import Foundation

public struct LiveChatMessage: Equatable, Sendable {
    public let author: String
    public let text: String
    public let color: UInt32
}

enum LivePacket {
    static func make(operation: UInt32, body: Data = Data()) -> Data {
        var result = Data()
        for word in [UInt32(body.count + 16), 0x0010_0001, operation, 1] {
            withUnsafeBytes(of: word.bigEndian) { result.append(contentsOf: $0) }
        }
        result.append(body)
        return result
    }

    enum Event: Equatable, Sendable {
        case connected
        case message(LiveChatMessage)
    }

    // One WebSocket frame may contain many length-prefixed packets. Protocol 2
    // wraps the inner sequence in zlib. Limit expanded output and nesting.
    static func events(_ bytes: Data, nested: Bool = false) throws -> [Event] {
        var result = [Event]()
        var index = bytes.startIndex
        func number(_ offset: Int, _ count: Int) -> Int {
            bytes[(index + offset)..<(index + offset + count)].reduce(0) { $0 << 8 | Int($1) }
        }
        while index + 16 <= bytes.endIndex {
            let length = number(0, 4), header = number(4, 2), version = number(6, 2), op = number(8, 4)
            guard header >= 16, length >= header, length <= bytes.endIndex - index else { break }
            let body = bytes[(index + header)..<(index + length)]
            index += length
            guard op == 5 || op == 8 else { continue }
            if version == 2, !nested, body.count > 6 {
                var buffer = Data(count: 2 * 1024 * 1024)
                let count = buffer.withUnsafeMutableBytes { dst in
                    body.dropFirst(2).dropLast(4).withUnsafeBytes { src in
                        compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, dst.count,
                                                  src.bindMemory(to: UInt8.self).baseAddress!, src.count,
                                                  nil, COMPRESSION_ZLIB)
                    }
                }
                if count > 0, count < buffer.count {
                    result += try events(buffer.prefix(count), nested: true)
                }
                continue
            }
            guard version <= 1, let payload = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { continue }
            if op == 8 {
                guard payload["code"] as? Int == 0 else { throw BiliError.network("直播弹幕连接未获准") }
                result.append(.connected)
                continue
            }
            guard let command = payload["cmd"] as? String, command.split(separator: ":").first == "DANMU_MSG",
                  let fields = payload["info"] as? [Any], fields.count >= 3,
                  let text = fields[1] as? String, !text.isEmpty else { continue }
            let details = fields[0] as? [Any] ?? []
            let user = fields[2] as? [Any] ?? []
            let color = details.count > 3 ? details[3] as? UInt32 : nil
            let author = user.count > 1 ? user[1] as? String : nil
            result.append(.message(LiveChatMessage(author: String((author ?? "").prefix(60)),
                                                    text: String(text.prefix(240)), color: color ?? 0xffffff)))
        }
        return result
    }
}

private struct LiveChatEndpoint: Decodable {
    struct Host: Decodable { let host: String; let wss_port: Int }
    let host_list: [Host]
    let token: String
}

extension BiliClient {
    /// Read-only subscription. The socket receives a room token, never account cookies.
    public func receiveLiveChat(room: Int64, onEvent: @Sendable ([LiveChatMessage]) async -> Void) async throws {
        let uid = currentUser?.id
        await api.ensureBuvid()
        let info = try await api.getJSON(LiveChatEndpoint.self, path: "/xlive/web-room/v1/index/getDanmuInfo",
            params: ["id":String(room), "type":"0"], base: "https://api.live.bilibili.com", wbi: true,
            referer: LiveLink.url(room).absoluteString, timeout: 8)
        try Task.checkCancellation()
        guard currentUser?.id == uid,
              let host = info.host_list.first(where: { [443, 2245].contains($0.wss_port) && $0.host.hasSuffix(".chat.bilibili.com") }),
              let url = URL(string: "wss://\(host.host):\(host.wss_port)/sub"), url.host == host.host, !info.token.isEmpty else {
            throw BiliError.network("直播弹幕服务不可用")
        }
        let hello: [String: Any] = [
            "uid": uid ?? 0, "roomid": room, "protover": 2, "platform": "web", "type": 2,
            "buvid": api.cookies.value("buvid3") ?? "", "key": info.token
        ]
        let auth = LivePacket.make(operation: 7, body: try JSONSerialization.data(withJSONObject: hello))
        let session = URLSession(configuration: .ephemeral)
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("https://live.bilibili.com", forHTTPHeaderField: "Origin")
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 1024 * 1024
        defer { session.invalidateAndCancel() }
        try await withTaskCancellationHandler {
            socket.resume()
            try await socket.send(.data(auth))
            let pulse = Task {
                do {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(25))
                        try await socket.send(.data(LivePacket.make(operation: 2)))
                    }
                } catch {
                    if !Task.isCancelled { socket.cancel(with: .goingAway, reason: nil) }
                }
            }
            defer { pulse.cancel(); socket.cancel(with: .goingAway, reason: nil) }
            while !Task.isCancelled {
                guard case let .data(data) = try await socket.receive() else { continue }
                let events = try LivePacket.events(data)
                guard !events.isEmpty, !Task.isCancelled, currentUser?.id == uid else { continue }
                await onEvent(events.compactMap { if case .message(let message) = $0 { message } else { nil } })
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}
