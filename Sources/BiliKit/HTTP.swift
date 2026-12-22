import Foundation

/// HTTP 层：URLSession + 自管 cookie + WBI 懒初始化 + 错误映射。
/// 基址 `https://api.bilibili.com`，登录走 `https://passport.bilibili.com`。
final class BiliHTTP: @unchecked Sendable {

    static let apiBase = "https://api.bilibili.com"
    static let passportBase = "https://passport.bilibili.com"
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"

    let cookies: CookieStore

    private let session: URLSession
    private let wbiLock = NSLock()
    private var mixinKey: String?
    private let buvidLock = NSLock()
    private var buvidReady = false

    init(persistent: Bool = true, configuration: URLSessionConfiguration = .ephemeral) {
        cookies = CookieStore(persistent: persistent)
        let config = configuration
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        session = URLSession(configuration: config)
    }

    // MARK: - 对外请求

    /// GET JSON 接口，返回信封里的 data（code != 0 抛 BiliError.api）。
    /// `wbi` 为 true 时做 WBI 签名，遇 -352/412 刷新 mixin key 重试一次。
    /// `tolerateCodes` 里的 code 不视为错误（如 nav 游客态的 -101 仍带可用 data）。
    func getJSON<T: Decodable>(
        _ type: T.Type,
        path: String,
        params: [String: String] = [:],
        base: String = BiliHTTP.apiBase,
        wbi: Bool = false,
        referer: String? = nil,
        tolerateCodes: Set<Int> = [],
        timeout: TimeInterval? = nil
    ) async throws -> T {
        do {
            return try await performJSON(
                type, path: path, params: params, base: base,
                wbi: wbi, referer: referer, tolerateCodes: tolerateCodes, timeout: timeout
            )
        } catch let error as BiliError {
            // WBI 失效：刷新 mixin key 后重试一次
            if case .api(let code, _) = error, code == -352 || code == 412, wbi {
                refreshWBI()
                return try await performJSON(
                    type, path: path, params: params, base: base,
                    wbi: wbi, referer: referer, tolerateCodes: tolerateCodes, timeout: timeout
                )
            }
            throw error
        }
    }

    /// GET 原始字节（弹幕 seg.so 的 protobuf）。
    /// B 站对超出视频时长的分段返回 304（无内容），按空段处理。
    func getData(
        path: String,
        params: [String: String] = [:],
        referer: String? = nil
    ) async throws -> Data {
        let query = buildQuery(params)
        var request = URLRequest(url: try url(from: Self.apiBase + path + "?" + query))
        applyHeaders(&request, referer: referer)
        let (data, response) = try await send(request)
        if response.statusCode == 304 {
            return Data()
        }
        try checkTransport(response, data: data)
        cookies.update(from: response)
        return data
    }

    /// POST 表单（如进度上报），仅校验返回 code（!=0 抛错）。
    func postForm(
        path: String,
        form: [String: String],
        base: String = BiliHTTP.apiBase,
        referer: String? = nil,
        cookies snapshot: [String: String]? = nil,
        jsonBody: Data? = nil,
        origin: String = "https://www.bilibili.com"
    ) async throws {
        let suffix = jsonBody == nil ? "" : "?" + buildQuery(form)
        var request = URLRequest(url: try url(from: base + path + suffix))
        applyHeaders(&request, referer: referer)
        if let snapshot {
            // Use exactly the session validated alongside this form's CSRF token.
            request.setValue(CookieStore.header(for: snapshot), forHTTPHeaderField: "Cookie")
        }
        if referer != nil { request.setValue(origin, forHTTPHeaderField: "Origin") }
        request.httpMethod = "POST"
        request.setValue(jsonBody == nil ? "application/x-www-form-urlencoded" : "application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonBody ?? Data(buildQuery(form).utf8)
        let (data, response) = try await send(request)
        try checkTransport(response, data: data)
        cookies.update(from: response)
        struct CodeOnly: Decodable {
            let code: Int
            let message: String
            enum CodingKeys: String, CodingKey { case code, message }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                code = c.flexInt(forKey: .code, default: -1)
                message = c.flexString(forKey: .message)
            }
        }
        let env = try JSONDecoder().decode(CodeOnly.self, from: data)
        guard env.code == 0 else {
            throw BiliError.api(code: env.code, message: env.message)
        }
    }

    /// 拉 nav（同时给 WBI 和用户信息用）。
    /// 特例：游客态 nav 返回 code -101（账号未登录），但 data 里有 isLogin/wbi_img，必须放行。
    func fetchNav() async throws -> NavDTO {
        try await getJSON(NavDTO.self, path: "/x/web-interface/nav", tolerateCodes: [-101])
    }

    /// 缺 buvid3 时拉一次 finger/spi 补齐（游客态风控需要）。
    func ensureBuvid() async {
        guard !isBuvidReady() else { return }
        struct SpiDTO: Decodable {
            let b3: String
            let b4: String
            enum CodingKeys: String, CodingKey {
                case b3 = "b_3"
                case b4 = "b_4"
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                b3 = c.flexString(forKey: .b3)
                b4 = c.flexString(forKey: .b4)
            }
        }
        if let spi = try? await getJSON(SpiDTO.self, path: "/x/frontend/finger/spi") {
            var values: [String: String] = [:]
            if !spi.b3.isEmpty { values["buvid3"] = spi.b3 }
            if !spi.b4.isEmpty { values["buvid4"] = spi.b4 }
            cookies.merge(values)
        }
        markBuvidReady()
    }

    /// 登录成功 / 退出后重置 WBI 缓存。
    func resetWBI() {
        storeMixinKey(nil)
    }

    // MARK: - 内部（锁封装成同步方法，避免 async 上下文直接加锁）

    private func cachedMixinKey() -> String? {
        wbiLock.lock()
        defer { wbiLock.unlock() }
        return mixinKey
    }

    private func storeMixinKey(_ key: String?) {
        wbiLock.lock()
        mixinKey = key
        wbiLock.unlock()
    }

    private func isBuvidReady() -> Bool {
        buvidLock.lock()
        defer { buvidLock.unlock() }
        return buvidReady || cookies.value("buvid3") != nil
    }

    private func markBuvidReady() {
        buvidLock.lock()
        buvidReady = true
        buvidLock.unlock()
    }

    private func performJSON<T: Decodable>(
        _ type: T.Type,
        path: String,
        params: [String: String],
        base: String,
        wbi: Bool,
        referer: String?,
        tolerateCodes: Set<Int>,
        timeout: TimeInterval?
    ) async throws -> T {
        var query = buildQuery(params)
        if wbi {
            let mixin = try await fetchMixinKey()
            query = WBI.signedQuery(params, mixinKey: mixin)
        }
        let urlString = base + path + "?" + query
        var request = URLRequest(url: try url(from: urlString))
        if let timeout { request.timeoutInterval = timeout }
        applyHeaders(&request, referer: referer)
        let (data, response) = try await send(request)
        try checkTransport(response, data: data)
        cookies.update(from: response)
        return try Self.decodeEnvelope(type, from: data, tolerateCodes: tolerateCodes)
    }

    /// 懒初始化 mixin key：拉 nav 的 wbi_img，取 img_key/sub_key 置换出 32 字节。
    private func fetchMixinKey() async throws -> String {
        if let key = cachedMixinKey() {
            return key
        }
        let nav = try await fetchNav()
        let imgKey = nav.imgUrl.split(separator: "/").last.map {
            $0.split(separator: ".").first.map(String.init) ?? ""
        } ?? ""
        let subKey = nav.subUrl.split(separator: "/").last.map {
            $0.split(separator: ".").first.map(String.init) ?? ""
        } ?? ""
        guard let key = WBI.mixinKey(imgKey: imgKey, subKey: subKey), !key.isEmpty else {
            throw BiliError.decode("WBI key 生成失败")
        }
        storeMixinKey(key)
        return key
    }

    private func refreshWBI() {
        storeMixinKey(nil)
    }

    private func applyHeaders(_ request: inout URLRequest, referer: String?) {
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer ?? "https://www.bilibili.com", forHTTPHeaderField: "Referer")
        let header = cookies.cookieHeader
        if !header.isEmpty {
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw BiliError.network("非 HTTP 响应")
            }
            return (data, http)
        } catch let error as BiliError {
            throw error
        } catch {
            throw BiliError.network(error.localizedDescription)
        }
    }

    private func checkTransport(_ response: HTTPURLResponse, data: Data) throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 412:
            throw BiliError.api(code: 412, message: "请求被风控拦截")
        default:
            throw BiliError.network("HTTP \(response.statusCode)")
        }
    }

    private func url(from text: String) throws -> URL {
        guard let u = URL(string: text) else {
            throw BiliError.network("非法 URL：\(text)")
        }
        return u
    }

    /// query 拼接（RFC3986 编码）。
    private func buildQuery(_ params: [String: String]) -> String {
        params
            .sorted { $0.key < $1.key }
            .map { "\(WBI.encode($0.key))=\(WBI.encode($0.value))" }
            .joined(separator: "&")
    }

    private static func decodeEnvelope<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        tolerateCodes: Set<Int> = []
    ) throws -> T {
        let envelope: BiliEnvelope<T>
        do {
            envelope = try JSONDecoder().decode(BiliEnvelope<T>.self, from: data)
        } catch let error as BiliError {
            throw error
        } catch DecodingError.keyNotFound(let key, let context) {
            let path = (context.codingPath + [key]).map(\.stringValue).joined(separator: ".")
            throw BiliError.decode("缺少字段 \(path)")
        } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context) {
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            throw BiliError.decode("字段格式异常 \(path)")
        } catch {
            throw BiliError.decode("响应格式异常")
        }
        guard envelope.code == 0 || tolerateCodes.contains(envelope.code) else {
            throw BiliError.api(code: envelope.code, message: envelope.message)
        }
        guard let payload = envelope.data else {
            throw BiliError.decode("data 为空")
        }
        return payload
    }
}
