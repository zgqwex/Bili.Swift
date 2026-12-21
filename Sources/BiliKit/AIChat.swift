import Foundation

public struct AIServiceError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
}

/// OpenAI-compatible services are separate from the signed Bilibili session.
/// A redirected request must never carry the original credentials to a new server.
private final class ChatDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

public struct AIChat: Sendable {
    public let base: URL
    private let key: String

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: ChatDelegate(), delegateQueue: nil)
    }()

    public init(address: String, key: String) throws {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var url = URL(string: input), let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host)) else {
            throw AIServiceError("请填写 HTTPS 服务地址。本机可使用 http://localhost 或 127.0.0.1。")
        }
        if url.path.hasSuffix("/chat/completions") {
            url.deleteLastPathComponent()
            url.deleteLastPathComponent()
        }
        self.base = url
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if host == "api.xiaomimimo.com", self.key.hasPrefix("tp-") || self.key.hasPrefix("ttp-") {
            throw AIServiceError("这是 MiMo Token Plan 密钥。普通 API 请使用按量付费密钥。")
        }
        if host == "token-plan-cn.xiaomimimo.com", self.key.hasPrefix("sk-") {
            throw AIServiceError("这是按量付费密钥，请返回选择 MiMo API。")
        }
        guard !self.key.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw AIServiceError("密钥中不应包含空格或换行。")
        }
    }

    private func request(_ path: String) -> URLRequest {
        var value = URLRequest(url: base.appendingPathComponent(path))
        value.httpShouldHandleCookies = false
        if !key.isEmpty { value.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        return value
    }

    func chatRequest(model: String, instructions: String, input: String, stream: Bool) throws -> URLRequest {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { throw AIServiceError("请填写模型 ID。") }
        var value = request("chat/completions")
        value.httpMethod = "POST"
        value.setValue("application/json", forHTTPHeaderField: "Content-Type")
        value.setValue(stream ? "text/event-stream" : "application/json", forHTTPHeaderField: "Accept")
        value.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": id, "stream": stream,
            "messages": [["role": "system", "content": instructions], ["role": "user", "content": input]]
        ])
        return value
    }

    public func models() async throws -> [String] {
        struct Models: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        var query = request("models")
        query.timeoutInterval = 20
        let (data, response) = try await Self.session.data(for: query)
        try Self.check(response)
        guard let result = try? JSONDecoder().decode(Models.self, from: data) else {
            throw AIServiceError("此服务未提供兼容的模型列表，请手动填写模型 ID。")
        }
        let models = Set(result.data.map(\.id).filter { !$0.isEmpty })
        guard !models.isEmpty else { throw AIServiceError("没有可用模型，请手动填写或先安装模型。") }
        return models.sorted()
    }

    public func complete(model: String, instructions: String, input: String, stream: Bool,
                         update: @MainActor @Sendable (String) -> Void) async throws {
        let query = try chatRequest(model: model, instructions: instructions, input: input, stream: stream)
        let (bytes, response) = try await Self.session.bytes(for: query)
        try Self.check(response)
        var result = ""
        var last = ContinuousClock.now
        if !stream || response.mimeType == "application/json" {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            result = try Self.content(data)
        } else {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:") else { continue }
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard !payload.isEmpty else { continue }
                let delta = try Self.content(Data(payload.utf8))
                guard !delta.isEmpty else { continue }
                let first = result.isEmpty
                result += delta
                if first || last.duration(to: .now) > .milliseconds(50) {
                    await update(result)
                    last = .now
                }
            }
        }
        try Task.checkCancellation()
        guard !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIServiceError("模型没有返回正文，请检查模型 ID 或关闭流式响应后重试。")
        }
        await update(result)
    }

    static func content(_ data: Data) throws -> String {
        struct Reply: Decodable {
            struct Message: Decodable { let content: String? }
            struct Choice: Decodable { let message, delta: Message? }
            let choices: [Choice]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
            throw AIServiceError("无法解析模型响应，请确认服务兼容 Chat Completions。")
        }
        let first = reply.choices.first
        return first?.delta?.content ?? first?.message?.content ?? ""
    }

    private static func check(_ response: URLResponse) throws {
        guard let code = (response as? HTTPURLResponse)?.statusCode else { throw AIServiceError("服务未返回 HTTP 响应。") }
        switch code {
        case 200..<300: return
        case 300..<400: throw AIServiceError("服务要求重定向，请填写最终服务地址。")
        case 401, 403: throw AIServiceError("服务拒绝访问，请检查 API 密钥和模型权限。")
        case 404: throw AIServiceError("找不到接口或模型，请检查服务地址和模型 ID。")
        case 429: throw AIServiceError("请求过于频繁或额度不足，请检查服务配额。")
        default: throw AIServiceError("服务请求失败（HTTP \(code)）。")
        }
    }
}
