import Combine
import Foundation

public enum Shelf: String, CaseIterable, Identifiable, Sendable {
    case favorites = "我的收藏"
    case later = "稍后再看"
    case history = "观看历史"
    public var id: Self { self }
}

public struct WatchRecord: Codable, Sendable {
    public let card: VideoCard
    public let cid: Int64
    public let part: Int
    public let seconds: Int
    public let duration: Int
    public let date: Date

    public var finished: Bool { duration > 0 && seconds >= max(duration - 5, Int(Double(duration) * 0.95)) }
    public var resumeSeconds: Double? { !finished && seconds >= 5 ? Double(seconds) : nil }
}

/// Legacy v1 storage. The app uses it only for guest playback positions.
/// Store only metadata, never signed stream URLs, tokens or downloaded media.
@MainActor
public final class LocalLibrary: ObservableObject {
    private struct Contents: Codable {
        var favorites: [VideoCard] = []
        var later: [VideoCard] = []
        var history: [WatchRecord] = []
    }

    @Published private var contents: Contents
    private let defaults: UserDefaults?
    private let key: String

    public init(userID: Int64? = nil, defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        key = "BiliSwift.library.v1." + (userID.map(String.init) ?? "guest")
        contents = defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    public func cards(_ shelf: Shelf) -> [VideoCard] {
        switch shelf {
        case .favorites: return contents.favorites
        case .later: return contents.later
        case .history: return contents.history.map(\.card)
        }
    }

    public func record(for id: String) -> WatchRecord? {
        contents.history.first { $0.card.id == id }
    }

    public func contains(_ id: String, in shelf: Shelf) -> Bool {
        cards(shelf).contains { $0.id == id }
    }

    public func toggle(_ card: VideoCard, in shelf: Shelf) {
        func update(_ list: inout [VideoCard]) {
            if let index = list.firstIndex(where: { $0.id == card.id }) {
                list.remove(at: index)
            } else {
                list.insert(card, at: 0)
            }
        }
        switch shelf {
        case .favorites: update(&contents.favorites)
        case .later: update(&contents.later)
        case .history: contents.history.removeAll { $0.card.id == card.id }
        }
        save()
    }

    public func remember(_ card: VideoCard, page: VideoPage, seconds: Int, duration: Int) {
        guard seconds > 0, page.id > 0 else { return }
        if let last = contents.history.first, last.card.id == card.id,
           last.cid == page.id, last.seconds == seconds, last.duration == duration { return }
        var history = contents.history.filter { $0.card.id != card.id }
        history.insert(WatchRecord(card: card, cid: page.id, part: page.index, seconds: seconds,
                                   duration: duration, date: Date()), at: 0)
        contents.history = Array(history.prefix(300))
        save()
    }

    public func clearHistory() {
        contents.history = []
        save()
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(contents) else { return }
        defaults.set(data, forKey: key)
    }
}

public extension VideoDetail {
    var card: VideoCard {
        VideoCard(id: bvid, title: title, coverURL: coverURL, authorName: authorName, authorAvatarURL: authorAvatarURL,
                  durationText: TextFormat.durationText(seconds: durationSeconds), playCountText: playCountText,
                  danmakuCountText: danmakuCountText, publishText: publishTimeText, aid: aid, authorMid: authorMid)
    }
}
