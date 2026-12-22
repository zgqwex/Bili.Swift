import Foundation

/// Bilibili publishes chapter times in seconds, independently for each CID.
public struct VideoChapter: Identifiable, Equatable, Sendable, Decodable {
    public let timestamp: Int
    public let title: String
    public var id: Int { timestamp }

    public init(timestamp: Int, title: String) {
        self.timestamp = timestamp
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum Key: CodingKey { case from, content, timestamp, title }

    public init(from decoder: Decoder) throws {
        // A malformed marker should not discard the rest of the chapter list.
        guard let c = try? decoder.container(keyedBy: Key.self) else {
            self.init(timestamp: -1, title: "")
            return
        }
        self.init(timestamp: c.flexInt(forKey: c.contains(.from) ? .from : .timestamp, default: -1),
                  title: c.flexString(forKey: c.contains(.content) ? .content : .title))
    }

    public static func normalized(_ input: [Self], duration: Int) -> [Self] {
        var seen = Set<Int>()
        return input.filter {
            $0.timestamp >= 0 && (duration <= 0 || $0.timestamp < duration)
                && !$0.title.isEmpty && seen.insert($0.timestamp).inserted
        }.sorted { $0.timestamp < $1.timestamp }
    }

    /// Only accept timestamps at the beginning of a line, never arbitrary numbers in prose.
    public static func timecodes(in text: String, duration: Int) -> [Self] {
        let entries: [Self] = text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let match = line.firstMatch(of: #/^\s*(?:[-*•]\s*)?[\[【(（]?([0-9]{1,3})[:：]([0-5][0-9])(?:[:：]([0-5][0-9]))?(?:[\]】)）\s\-—：]+)(.+)$/#) else { return nil }
            guard let first = Int(match.1), let second = Int(match.2) else { return nil }
            let value = first * 60 + second
            let time = match.3.flatMap { Int($0) }.map { value * 60 + $0 } ?? value
            return Self(timestamp: time, title: String(match.4))
        }
        return normalized(entries, duration: duration)
    }

    public static func current(in chapters: [Self], seconds: Double) -> Self? {
        guard seconds.isFinite else { return nil }
        return chapters.last { Double($0.timestamp) <= seconds }
    }
}

/// The player index also carries signed subtitle URLs. Fetch the index once
/// per part. AI transcripts and the playback timeline use the same index.
public struct PlayerMetadata: Decodable, Sendable {
    public let chapters: [VideoChapter]
    public let tracks: [SubtitleTrack]
    var subtitleURL: URL? { tracks.first?.url }

    private enum Key: CodingKey { case view_points }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let list = try? c.decode([VideoChapter].self, forKey: .view_points)
        chapters = VideoChapter.normalized(list ?? [], duration: 0)
        let index = try? SubtitleIndex(from: decoder)
        var seen = Set<URL>()
        tracks = (index?.subtitle?.subtitles ?? []).sorted { $0.priority < $1.priority }.compactMap { track in
            guard let url = track.url, seen.insert(url).inserted else { return nil }
            return SubtitleTrack(url: url, code: track.lan ?? "", title: track.lan_doc ?? track.lan ?? "字幕")
        }
    }
}

extension BiliClient {
    public func playerMetadata(detail: VideoDetail, cid: Int64) async throws -> PlayerMetadata {
        await api.ensureBuvid()
        try Task.checkCancellation()
        return try await api.getJSON(PlayerMetadata.self, path: "/x/player/wbi/v2",
            params: ["aid": String(detail.aid), "cid": String(cid), "bvid": detail.bvid],
            wbi: true, referer: VideoLink.url(for: detail.bvid).absoluteString, timeout: 12)
    }
}
