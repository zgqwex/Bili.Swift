import Foundation

// MARK: - 内容

extension BiliClient {

    /// 首页推荐流。refresh=true 拉新一页（刷新），false 在既有游标上加载更多。
    /// 无登录态也可以用：游客降级到热门榜（免登录、无 WBI），登录后走 wbi rcmd。
    public func recommendFeed(refresh: Bool) async throws -> [VideoCard] {
        let cursor = feedIndexForRequest(refresh: refresh)
        let cards = try await videos(in: isLoggedIn ? .recommended : .popular, page: cursor).cards
        advanceFeed(from: cursor)
        return cards
    }

    public func popularFeed(refresh: Bool) async throws -> [VideoCard] {
        let page = feedLock.withLock { refresh ? 1 : hotFeedPage }
        let cards = try await videos(in: .popular, page: page).cards
        feedLock.withLock { hotFeedPage = page + 1 }
        return cards
    }

    /// 视频详情（含分 P 列表）。
    public func videoDetail(bvid: String) async throws -> VideoDetail {
        await api.ensureBuvid()
        let dto = try await api.getJSON(
            ViewDTO.self,
            path: "/x/web-interface/view",
            params: ["bvid": bvid]
        )
        return dto.detail
    }

    /// 播放地址（DASH）。preferredQuality 传 VideoQuality.id（qn）；nil 表示默认最高可用。
    public func playInfo(bvid: String, cid: Int64, preferredQuality: Int?, progressive: Bool = false) async throws -> PlayInfo {
        await api.ensureBuvid()
        let params = [
            "bvid": bvid,
            "cid": String(cid),
            "fnver": "0",
            "fnval": progressive ? "1" : "4048", // dash | 4k | hdr | dolby | av1 等位
            "fourk": progressive ? "0" : "1",
            "qn": String(preferredQuality ?? (progressive ? 64 : 127)),
        ]
        let dto = try await api.getJSON(
            PlayInfoDTO.self,
            path: "/x/player/playurl",
            params: params,
            wbi: true,
            referer: "https://www.bilibili.com/video/\(bvid)" // 必须带视频页 Referer
        )

        // qn → 展示文本
        var labelMap: [Int: String] = [:]
        for (qn, desc) in zip(dto.acceptQuality, dto.acceptDescription) {
            labelMap[qn] = desc
        }
        if !progressive, let dash = dto.dash, !dash.video.isEmpty {
            let video: [StreamURL] = dash.video
                .compactMap { item in
                    guard let url = item.urls.first else { return nil }
                    return StreamURL(
                        url: url, backupURLs: Array(item.urls.dropFirst()),
                        bandwidth: item.bandwidth,
                        codecs: item.codecs.isEmpty ? nil : item.codecs,
                        qualityID: item.id,
                        qualityLabel: labelMap[item.id] ?? String(item.id),
                        width: item.width,
                        height: item.height
                    )
                }
                .sorted { $0.bandwidth > $1.bandwidth }
            let audio: [StreamURL] = dash.audio
                .compactMap { item in
                    guard let url = item.urls.first else { return nil }
                    return StreamURL(
                        url: url, backupURLs: Array(item.urls.dropFirst()),
                        bandwidth: item.bandwidth,
                        codecs: item.codecs.isEmpty ? nil : item.codecs,
                        qualityID: item.id,
                        qualityLabel: labelMap[item.id] ?? "音频",
                        width: 0,
                        height: 0
                    )
                }
                .sorted { $0.bandwidth > $1.bandwidth }
            let qualities = dto.menuOptions(playable: Set(video.map(\.qualityID)), dash: true, user: currentUser)
            return PlayInfo(videoStreams: video, audioStreams: audio, qualities: qualities)
        }

        // 无 DASH 只有 durl：取第一条合成 videoStreams，audioStreams 空
        if let durl = dto.durl, let first = durl.first, let url = first.urls.first {
            if progressive && durl.count != 1 {
                throw BiliError.decode("此视频为多段流，请在浏览器中打开")
            }
            let stream = StreamURL(
                url: url, backupURLs: Array(first.urls.dropFirst()),
                bandwidth: first.size,
                codecs: nil,
                qualityID: dto.quality,
                qualityLabel: labelMap[dto.quality] ?? String(dto.quality),
                width: 0,
                height: 0
            )
            let qualities = dto.menuOptions(playable: [dto.quality], dash: false, user: currentUser)
            return PlayInfo(videoStreams: [stream], audioStreams: [], qualities: qualities)
        }

        return PlayInfo(videoStreams: [], audioStreams: [], qualities: [])
    }

    /// 按时长拉取全部弹幕分段（protobuf，每段 6 分钟）。
    /// 返回的每段 Data 是 `DmSegMobileReply` 的 protobuf 编码，由 BiliDanmaku 解析。
    public func danmakuSegments(cid: Int64, durationSeconds: Int) async throws -> [Data] {
        // 每段 360 秒；时长未知至少拉 1 段
        let count = max(1, Int((Double(max(0, durationSeconds)) / 360.0).rounded(.up)))
        var result = [Data](repeating: Data(), count: count)

        // 并发度 ≤4，分批拉取，保持段序
        var start = 1
        while start <= count {
            let end = min(start + 3, count)
            try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                for index in start...end {
                    group.addTask { [api] in
                        let data = try await api.getData(
                            path: "/x/v2/dm/web/seg.so",
                            params: [
                                "type": "1",
                                "oid": String(cid),
                                "segment_index": String(index),
                            ]
                        )
                        return (index, data)
                    }
                }
                for try await (index, data) in group {
                    result[index - 1] = data
                }
            }
            start = end + 1
        }
        return result
    }

    /// 视频评论，按热度或时间。
    public func comments(oid: Int64, page: Int, byHot: Bool, type: Int = 1, root: Int64? = nil) async throws -> CommentPage {
        await api.ensureBuvid()
        let pn = max(1, page)
        var params = ["type": String(type), "oid": String(oid), "pn": String(pn), "ps": "20"]
        if let root { params["root"] = String(root) } else { params["sort"] = byHot ? "2" : "0" }
        let dto = try await api.getJSON(ReplyListDTO.self,
            path: root == nil ? "/x/v2/reply" : "/x/v2/reply/reply", params: params)
        let hasNext: Bool
        if let p = dto.page, p.size > 0 {
            hasNext = p.count > p.num * p.size
        } else {
            hasNext = dto.replies.count >= 20
        }
        return CommentPage(
            comments: dto.replies.map(\.comment),
            page: pn,
            hasNext: hasNext
        )
    }

    /// 播放进度心跳/上报（要求登录）。
    public func reportProgress(aid: Int64, cid: Int64, progressSeconds: Int) async throws {
        guard api.cookies.value("SESSDATA") != nil,
              let csrf = api.cookies.value("bili_jct"), !csrf.isEmpty
        else {
            throw BiliError.notLoggedIn
        }
        try await api.postForm(
            path: "/x/v2/history/report",
            form: [
                "aid": String(aid),
                "cid": String(cid),
                "progress": String(progressSeconds),
                "type": "3",
                "csrf": csrf,
            ]
        )
    }
}
