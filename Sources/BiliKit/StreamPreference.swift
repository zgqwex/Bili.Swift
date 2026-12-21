import Foundation

public enum VideoCodec: String, CaseIterable, Sendable {
    case automatic = "自动"
    case avc = "H.264"
    case hevc = "HEVC"
    case av1 = "AV1"

    func matches(_ codec: String?) -> Bool {
        let value = codec?.lowercased() ?? ""
        switch self {
        case .automatic: return true
        case .avc: return value.hasPrefix("avc") || value.hasPrefix("h264")
        case .hevc: return value.hasPrefix("hev") || value.hasPrefix("hvc")
        case .av1: return value.hasPrefix("av01") || value.hasPrefix("av1")
        }
    }
}

public extension PlayInfo {
    /// Keep the server's available tracks. A codec preference never forces a lower resolution.
    func preferredVideo(quality: Int?, codec: VideoCodec) -> StreamURL? {
        guard let first = videoStreams.first else { return nil }
        let target: Int
        if let quality, quality > 0 {
            let levels = videoStreams.map(\.qualityID)
            target = levels.filter { $0 <= quality }.max() ?? levels.min() ?? first.qualityID
        } else {
            target = first.qualityID
        }
        let tracks = videoStreams.filter { $0.qualityID == target }
        return tracks.first { codec.matches($0.codecs) } ?? tracks.first
    }
}
