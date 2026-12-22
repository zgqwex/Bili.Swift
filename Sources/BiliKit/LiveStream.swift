import Foundation

public struct LiveStream: Decodable, Sendable {
    public struct Line: Sendable {
        public let url: URL
        public let quality: Int
        public let isHLS: Bool
        public let isAVC: Bool
    }

    public let roomID: Int64
    public let uid: Int64
    public let status: Int
    public let restriction: String?
    public let qualities: [Int]
    private let labels: [Int: String]
    private let lines: [Line]

    public func label(_ quality: Int) -> String { labels[quality] ?? "画质 \(quality)" }

    // Pick an actual server rendition. Never synthesize a higher quality URL.
    public func candidates(system: Bool, requested: Int) -> [Line] {
        let sources = lines.filter { !system || $0.isHLS }
        let values = Set(sources.map(\.quality))
        let selected = values.filter { $0 <= requested }.max() ?? values.min()
        let matches = sources.filter { $0.quality == selected }
        // Try distinct transports before exhausting mirrors of the same stream.
        let primary = matches.filter { system || !$0.isHLS }
        let other = matches.filter { !system && $0.isHLS }
        return Array(primary.prefix(1)) + Array(other.prefix(1)) + primary.dropFirst() + other.dropFirst()
    }

    private enum Key: CodingKey {
        case room_id, uid, live_status, is_locked, is_hidden, encrypted, pwd_verified, playurl_info
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        roomID = c.flexInt64(forKey: .room_id)
        uid = c.flexInt64(forKey: .uid)
        status = c.flexInt(forKey: .live_status, default: -1)
        guard roomID > 0, status >= 0 else { throw BiliError.decode("缺少直播间状态") }
        if c.flexBool(forKey: .is_locked) || c.flexBool(forKey: .is_hidden) {
            restriction = "该直播间暂时无法观看"
        } else if c.flexBool(forKey: .encrypted) && !c.flexBool(forKey: .pwd_verified) {
            restriction = "该直播间需要在 B 站验证密码"
        } else if status != 1 {
            restriction = status == 2 ? "主播正在轮播，暂无实时直播" : "主播暂未开播"
        } else { restriction = nil }

        let play = restriction == nil ? try c.decodeIfPresent(Info.self, forKey: .playurl_info)?.playurl : nil
        var names: [Int: String] = [:]
        for q in play?.g_qn_desc ?? [] where !q.desc.isEmpty { names[q.qn] = q.desc }
        labels = names
        var levels = Set<Int>()
        var results = [Line]()
        var seen = Set<URL>()
        for stream in play?.stream ?? [] {
            let hls = stream.protocol_name == "http_hls"
            guard hls || stream.protocol_name == "http_stream" else { continue }
            for format in stream.format {
                for track in format.codec where track.current_qn > 0 && track.drm != true {
                    guard ["avc", "hevc"].contains(track.codec_name) else { continue }
                    for node in track.url_info {
                        guard let url = Self.address(host: node.host, path: track.base_url, extra: node.extra),
                              seen.insert(url).inserted else { continue }
                        levels.insert(track.current_qn)
                        levels.formUnion(track.accept_qn ?? [])
                        results.append(Line(url: url, quality: track.current_qn, isHLS: hls, isAVC: track.codec_name == "avc"))
                    }
                }
            }
        }
        qualities = levels.filter { $0 > 0 }.sorted(by: >)
        lines = results.filter(\.isAVC) + results.filter { !$0.isAVC }
    }

    private static func address(host: String, path: String, extra: String?) -> URL? {
        guard path.hasPrefix("/"), let url = URL(string: host + path + (extra ?? "")),
              url.scheme == "https", let domain = url.host?.lowercased(),
              url.user == nil, url.password == nil,
              [".bilivideo.com", ".bilivideo.cn", ".bilibili.com"].contains(where: domain.hasSuffix)
        else { return nil }
        return url
    }

    private struct Info: Decodable {
        struct Play: Decodable {
            struct Quality: Decodable { let qn: Int; let desc: String }
            struct Stream: Decodable {
                struct Format: Decodable {
                    struct Track: Decodable {
                        struct Node: Decodable { let host: String; let extra: String? }
                        let codec_name, base_url: String
                        let current_qn: Int
                        let accept_qn: [Int]?
                        let url_info: [Node]
                        let drm: Bool?
                    }
                    let codec: [Track]
                }
                let protocol_name: String
                let format: [Format]
            }
            let stream: [Stream]?
            let g_qn_desc: [Quality]?
        }
        let playurl: Play?
    }
}

extension BiliClient {
    public func liveStream(_ room: Int64, quality: Int) async throws -> LiveStream {
        try await liveRequest(LiveStream.self, "/xlive/web-room/v2/index/getRoomPlayInfo", [
            "room_id":String(room), "protocol":"0,1", "format":"0,1,2", "codec":"0,1",
            "qn":String(quality), "platform":"web", "ptype":"8"
        ], room: room)
    }
}
