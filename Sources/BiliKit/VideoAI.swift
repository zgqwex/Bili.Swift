import Foundation

public struct VideoConclusion: Decodable, Sendable {
    public typealias Chapter = VideoChapter

    public let summary: String
    public let chapters: [Chapter]

    private enum Key: CodingKey { case code, model_result, summary, outline }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Key.self)
        let result = try? data.nestedContainer(keyedBy: Key.self, forKey: .model_result)
        let text = result?.flexString(forKey: .summary).trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard data.flexInt(forKey: .code, default: -1) == 0, !text.isEmpty else {
            throw AIServiceError("B 站暂未提供这一分集的 AI 总结。")
        }
        summary = text
        let list = try? result?.decode([Chapter].self, forKey: .outline)
        chapters = Chapter.normalized(list ?? [], duration: 0)
    }
}

struct SubtitleIndex: Decodable {
    struct Track: Decodable {
        let lan: String?
        let lan_doc: String?
        let subtitle_url: String?

        var url: URL? {
            guard let url = httpsURL(subtitle_url ?? ""), url.scheme == "https",
                  let host = url.host?.lowercased(), url.user == nil, url.password == nil,
                  host.hasSuffix(".hdslb.com") || host.hasSuffix(".bilibili.com") else { return nil }
            return url
        }
        var priority: Int {
            let code = lan?.lowercased() ?? ""
            let chinese = code.hasPrefix("zh") || code.hasPrefix("ai-zh")
            return (chinese ? 0 : 2) + (code.hasPrefix("ai-") ? 1 : 0)
        }
    }
    struct Tracks: Decodable { let subtitles: [Track]? }
    let subtitle: Tracks?

    var preferred: URL? {
        subtitle?.subtitles?.filter { $0.url != nil }.min { $0.priority < $1.priority }?.url
    }
}

struct SubtitleDocument: Decodable {
    struct Line: Decodable {
        let content: String?
        let from: Double
        let to: Double
        private enum Key: CodingKey { case content, from, to }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            content = try? c.decode(String.self, forKey: .content)
            from = c.flexDouble(forKey: .from, default: -1)
            to = c.flexDouble(forKey: .to, default: -1)
        }
    }
    let body: [Line]

    var text: String { transcript(timed: false) }

    func transcript(timed: Bool) -> String {
        var last = -15
        return body.compactMap { line -> String? in
            guard let text = line.content?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            let start = line.from
            guard timed, start.isFinite, start >= 0, start < Double(Int.max),
                  Int(start) - last >= 15 else { return text }
            last = Int(start)
            return "[\(TextFormat.durationText(seconds: last))] \(text)"
        }.joined(separator: "\n")
    }
}

extension BiliClient {
    public func videoConclusion(detail: VideoDetail, cid: Int64) async throws -> VideoConclusion {
        await api.ensureBuvid()
        try Task.checkCancellation()
        return try await api.getJSON(VideoConclusion.self, path: "/x/web-interface/view/conclusion/get",
            params: ["aid": String(detail.aid), "cid": String(cid), "bvid": detail.bvid, "up_mid": String(detail.authorMid)],
            wbi: true, referer: VideoLink.url(for: detail.bvid).absoluteString, timeout: 15)
    }

    public func subtitleText(detail: VideoDetail, cid: Int64, metadata: PlayerMetadata? = nil, timed: Bool = false) async throws -> String? {
        if let url = metadata?.subtitleURL, let text = try? await downloadSubtitle(url, timed: timed) { return text }
        // Retry with a fresh index if the signed URL has expired.
        try Task.checkCancellation()
        guard let url = try await playerMetadata(detail: detail, cid: cid).subtitleURL else { return nil }
        return try await downloadSubtitle(url, timed: timed)
    }

    private func downloadSubtitle(_ url: URL, timed: Bool) async throws -> String? {
        let text = try await subtitleDocument(url).transcript(timed: timed)
        return text.isEmpty ? nil : text
    }

    public func captions(_ track: SubtitleTrack) async throws -> SubtitleTimeline {
        try await SubtitleTimeline(subtitleDocument(track.url))
    }

    private func subtitleDocument(_ url: URL) async throws -> SubtitleDocument {
        try Task.checkCancellation()
        // Signed subtitle URLs are self-contained. Do not forward account cookies to the CDN.
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue("https://www.bilibili.com/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw BiliError.network("字幕下载失败") }
        return try JSONDecoder().decode(SubtitleDocument.self, from: data)
    }
}

/// Build a bounded, labelled source for a single video part. Long transcripts use
/// evenly spaced excerpts so the end of the video is also represented.
public struct VideoAIInput: Sendable {
    public let text: String
    public let source: String
    private let subtitleTimes: Set<Int>

    public func chapters(from response: String, duration: Int) -> [VideoChapter] {
        guard !subtitleTimes.isEmpty else { return [] }
        return VideoChapter.timecodes(in: response, duration: duration)
            .filter { subtitleTimes.contains($0.timestamp) }
    }

    public init(detail: VideoDetail, part: VideoPage, subtitles: String?, comments: [String]?, onDevice: Bool) {
        var sections = ["标题\n" + String(detail.title.prefix(160))]
        var sources = ["标题"]
        if detail.pages.count > 1 {
            sections.append("当前分集\nP\(part.index) " + String(part.title.prefix(120)))
        }
        let description = detail.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty {
            sections.append("简介\n" + String(description.prefix(onDevice ? 300 : 1500)))
            sources.append("简介")
        }
        if let subtitles, !subtitles.isEmpty {
            let limit = onDevice ? 1000 : 16000
            let sampled = subtitles.count > limit
            let label = sampled ? "字幕节选" : "字幕"
            let lines = Self.excerpts(subtitles, limit: limit)
            subtitleTimes = Set(VideoChapter.timecodes(in: lines, duration: part.durationSeconds).map(\.timestamp))
            sections.append(label + "\n" + lines)
            sources.append(label)
        } else {
            subtitleTimes = []
            sections.append("未取得字幕。不能推测未提供的视频内容。")
            sources.append("未取得字幕")
        }
        if let comments {
            let lines = comments.prefix(onDevice ? 4 : 10).map { String($0.prefix(onDevice ? 70 : 180)) }
            sections.append(lines.isEmpty ? "未取得热门评论" : "热门评论\n" + lines.joined(separator: "\n"))
            sources.append(lines.isEmpty ? "未取得热评" : "\(lines.count) 条热评")
        }
        text = sections.joined(separator: "\n\n")
        source = sources.joined(separator: " · ")
    }

    static func excerpts(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let parts = 8
        let length = limit / parts
        let characters = Array(text)
        return (0..<parts).map { index in
            let start = index * (characters.count - length) / (parts - 1)
            return String(characters[start..<(start + length)])
        }.joined(separator: "\n…\n")
    }
}
