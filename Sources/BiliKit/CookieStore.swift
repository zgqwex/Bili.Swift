import Foundation

/// 自管 Cookie 罐：请求手动拼 `Cookie` 头，响应解析 `Set-Cookie` 回写。
/// 持久化到 UserDefaults（key 见 `persistenceKey`），JSON 编码。
final class CookieStore: @unchecked Sendable {
    static let persistenceKey = "BiliSwift.cookies"

    private let lock = NSLock()
    private var storage: [String: String] = [:]

    private let persistent: Bool

    init(persistent: Bool = true) {
        self.persistent = persistent
        if persistent { load() }
    }

    var cookieHeader: String {
        lock.lock()
        defer { lock.unlock() }
        return Self.header(for: storage)
    }

    static func header(for cookies: [String: String]) -> String {
        cookies.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    var snapshot: [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func value(_ name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[name]
    }

    /// 合并一批 cookie 并持久化（同名覆盖）。
    func merge(_ values: [String: String]) {
        guard !values.isEmpty else { return }
        lock.lock()
        for (k, v) in values { storage[k] = v }
        lock.unlock()
        persist()
    }

    /// 仅在缺失时补写（用于 data.url 兜底，不覆盖 Set-Cookie 已写入的值）。
    func fillMissing(_ values: [String: String]) {
        guard !values.isEmpty else { return }
        lock.lock()
        for (k, v) in values where storage[k] == nil { storage[k] = v }
        lock.unlock()
        persist()
    }

    func clear() {
        lock.lock()
        storage = [:]
        lock.unlock()
        if persistent { UserDefaults.standard.removeObject(forKey: Self.persistenceKey) }
    }

    /// 解析响应的 Set-Cookie 头并回写。
    func update(from response: HTTPURLResponse) {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie"), !header.isEmpty else { return }
        merge(Self.parseSetCookie(header))
    }

    /// 从（可能被合并成一行的）Set-Cookie 头提取 name=value。
    /// 合并串里 Expires 的 ", " 之后是日期，不会匹配 `name=`，借此切分。
    static func parseSetCookie(_ header: String) -> [String: String] {
        var result: [String: String] = [:]
        for part in splitSetCookie(header) {
            let pair = part.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            result[name] = value
        }
        return result
    }

    /// 按「, 后面跟着 name=」切分合并的 Set-Cookie（不切日期里的逗号）。
    private static func splitSetCookie(_ header: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #",\s*(?=[A-Za-z0-9_]+=)"#) else {
            return [header]
        }
        let ns = header as NSString
        let range = NSRange(location: 0, length: ns.length)
        var parts: [String] = []
        var last = 0
        for match in regex.matches(in: header, range: range) {
            parts.append(ns.substring(with: NSRange(location: last, length: match.range.location - last)))
            last = match.range.location + match.range.length
        }
        parts.append(ns.substring(from: last))
        return parts
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.persistenceKey),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return }
        lock.lock()
        storage = dict
        lock.unlock()
    }

    private func persist() {
        guard persistent else { return }
        lock.lock()
        let dict = storage
        lock.unlock()
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: Self.persistenceKey)
        }
    }
}
