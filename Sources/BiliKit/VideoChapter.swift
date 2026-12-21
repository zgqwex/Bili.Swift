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
/// per part and only download caption text when a user actually requests AI.
public struct PlayerMetadata: Decodable, Sendable {
    public let chapters: [VideoChapter]
    let subtitleURL: URL?

    private enum Key: CodingKey { case view_points }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let list = try? c.decode([VideoChapter].self, forKey: .view_points)
        chapters = VideoChapter.normalized(list ?? [], duration: 0)
        subtitleURL = (try? SubtitleIndex(from: decoder))?.preferred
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
