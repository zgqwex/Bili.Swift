import BiliKit
import BiliPlayer
import Foundation

/// Shared by settings, playback and the navigation bar. Existing keys keep their v0.2.3 values.
enum Preferences {
    static let speed = "BiliSwift.playbackRate"
    static let rates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    static let volume = "BiliSwift.startVolume"
    static let forward = "BiliSwift.seekForward"
    static let backward = "BiliSwift.seekBackward"
    static let codec = "BiliSwift.preferredCodec"
    static let quality = "BiliSwift.preferredQuality"
    static let nextPart = "BiliSwift.autoNextPart"
    static let hideInspector = "BiliSwift.hideInspector"
    static let newestComments = "BiliSwift.newestComments"
    static let softwareDecoding = "BiliSwift.mpv.softwareDecoding"
    static let cache = "BiliSwift.mpv.cacheMiB"
    static let backCache = "BiliSwift.mpv.backCacheMiB"
    static let screenshot = "BiliSwift.screenshotAction"
    static let danmaku = "BiliSwift.dmVisible"
    static let area = "BiliSwift.dmArea"
    static let hideTop = "BiliSwift.hideTop"
    static let hiddenNav = "BiliSwift.hiddenNav"
    static let startup = "BiliSwift.startup"
    static let search = "BiliSwift.searchOrder"
    static let videoMoments = "BiliSwift.lastMomentSectionIsVideo"
    static let quitOnClose = "BiliSwift.quitOnClose"
    static let manualPaging = "BiliSwift.manualPaging"

    static func register() {
        UserDefaults.standard.register(defaults: [
            speed: 1.0, volume: 100.0, forward: 10, backward: 10, danmaku: true, area: 1.0,
            cache: 256, backCache: 64, "BiliSwift.resume": true
        ])
    }

    static func mpvOptions(_ defaults: UserDefaults = .standard, live: Bool = false) -> MPVOptions {
        MPVOptions(hardwareDecoding: !defaults.bool(forKey: softwareDecoding),
                   cacheMiB: defaults.integer(forKey: cache), backCacheMiB: defaults.integer(forKey: backCache), live: live)
    }
}

enum SidebarItem: Int, CaseIterable, Identifiable {
    case popular = 1, following = 2, classics = 4, live = 8, anime = 16, film = 32, article = 64
    var id: Int { rawValue }
    var label: (name: String, icon: String) {
        switch self {
        case .popular: ("流行", "paperplane")
        case .following: ("动态", "person.2")
        case .classics: ("视频", "play.rectangle")
        case .live: ("直播", "dot.radiowaves.left.and.right")
        case .anime: ("动画", "play.tv")
        case .film: ("影视", "film")
        case .article: ("文章", "doc.text")
        }
    }

    var feed: VideoFeed? {
        switch self {
        case .popular: .recommended
        case .following: .following
        case .classics: .channel(1005, 0, .relevance)
        case .anime: .ranking(region: 1005)
        case .film: .ranking(region: 1001)
        case .live, .article: nil
        }
    }
}

enum StartPage: String, CaseIterable {
    case recommended = "推荐视频", popular = "热门", following = "关注动态", favorites = "我的收藏"
    case later = "稍后再看", history = "观看历史", live = "直播"

    var section: SectionPage {
        switch self {
        case .recommended: .online(.recommended)
        case .popular: .online(.popular)
        case .following: .online(.following)
        case .favorites: .account(.favorites)
        case .later: .account(.later)
        case .history: .account(.history)
        case .live: .live
        }
    }
}
