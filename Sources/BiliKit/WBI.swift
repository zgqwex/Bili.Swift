import Foundation
import CryptoKit

/// WBI 签名：mixer key 置换表 + query 排序 + wts + w_rid=MD5。
/// 算法对照 bili-kernel `BiliAuthenticator.InitializeWbiAsync` / `GenerateWbi` / `GenerateRID`。
enum WBI {

    /// mixin key 字节置换表（与 reference 完全一致）。
    static let mixinKeyEncTab: [Int] = [
        46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49, 33, 9, 42,
        19, 29, 28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60,
        51, 30, 4, 22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
    ]

    /// 由 nav 的 img_key/sub_key 生成 32 字节 mixin key。
    static func mixinKey(imgKey: String, subKey: String) -> String? {
        let raw = Array((imgKey + subKey).utf8)
        guard raw.count >= mixinKeyEncTab.max()! + 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(mixinKeyEncTab.count)
        for index in mixinKeyEncTab {
            bytes.append(raw[index])
        }
        return String(decoding: bytes, as: UTF8.self).prefix(32).description
    }

    /// RFC3986 百分号编码（`!'()*` 也转义）。
    static func encode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// 对参数做 WBI 签名，返回可直接拼在 `?` 之后的 query（含 wts 与 w_rid）。
    static func signedQuery(_ parameters: [String: String], mixinKey: String) -> String {
        var params = parameters
        if params["wts"] == nil {
            params["wts"] = String(Int(Date().timeIntervalSince1970))
        }
        let query = params
            .sorted { $0.key < $1.key }
            .map { "\(encode($0.key))=\(encode($0.value))" }
            .joined(separator: "&")
        let wRid = md5Hex(query + mixinKey)
        return query + "&w_rid=" + wRid
    }

    static func md5Hex(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
