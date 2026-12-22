import Foundation

public struct SubtitleTrack: Sendable, Hashable, Identifiable {
    let url: URL
    public let code: String
    public let title: String
    public var id: URL { url }
}

public struct SubtitleTimeline: Sendable {
    private struct Cue: Sendable {
        let start, end: Double
        let text: String
        let latestEnd: Double
    }
    private let cues: [Cue]
    init(_ document: SubtitleDocument) {
        var latest = 0.0
        cues = document.body.sorted { $0.from < $1.from }.compactMap { row in
            guard let text = row.content?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty, row.from.isFinite, row.from >= 0, row.to.isFinite, row.to > row.from else { return nil }
            latest = max(latest, row.to)
            return Cue(start: row.from, end: row.to, text: text, latestEnd: latest)
        }
    }

    public func text(at seconds: Double) -> String {
        var lo = 0, hi = cues.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= seconds { lo = mid + 1 } else { hi = mid }
        }
        var lines = [String]()
        while lo > 0 && cues[lo - 1].latestEnd > seconds {
            lo -= 1
            if cues[lo].end > seconds { lines.append(cues[lo].text) }
        }
        return lines.reversed().joined(separator: "\n")
    }
}
