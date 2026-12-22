import Foundation

extension BiliClient {
    func createdFolders(aid: Int64? = nil) async throws -> [FavoriteFolder] {
        guard let user = currentUser else { throw BiliError.notLoggedIn }
        var params = ["up_mid": String(user.id), "type": "2"]
        if let aid { params["rid"] = String(aid) }
        return try await api.getJSON(FoldersDTO.self, path: "/x/v3/fav/folder/created/list-all", params: params).created
    }

    func collectedFolders() async throws -> [FavoriteFolder] {
        guard let user = currentUser else { throw BiliError.notLoggedIn }
        var folders = [FavoriteFolder]()
        var seen = Set<String>()
        var page = 1
        while true {
            try Task.checkCancellation()
            guard currentUser?.id == user.id else { throw BiliError.expired }
            let data = try await api.getJSON(FoldersDTO.self, path: "/x/v3/fav/folder/collected/list",
                params: ["up_mid": String(user.id), "platform": "web", "pn": String(page), "ps": "20"])
            let fresh = data.folders.filter { seen.insert($0.id).inserted }
            folders += fresh
            if !data.hasMore || fresh.isEmpty { return folders }
            page += 1
        }
    }

    func favorites(in folder: FavoriteFolder, page: Int) async throws -> FavoriteVideosDTO {
        guard isLoggedIn else { throw BiliError.notLoggedIn }
        if folder.kind == .season {
            // The season endpoint returns the entire collection, without a has_more cursor.
            return try await api.getJSON(FavoriteVideosDTO.self, path: "/x/space/fav/season/list",
                params: ["season_id": String(folder.mediaID), "pn": String(page), "ps": "20"])
        }
        return try await api.getJSON(FavoriteVideosDTO.self, path: "/x/v3/fav/resource/list",
            params: ["media_id": String(folder.mediaID), "pn": String(page), "ps": "20", "order": "mtime",
                     "type": "0", "tid": "0", "platform": "web"])
    }

    func watchLater() async throws -> [VideoCard] {
        guard isLoggedIn else { throw BiliError.notLoggedIn }
        // The unpaged web view returns the full playable queue, including already watched videos.
        return try await api.getJSON(WatchLaterDTO.self, path: "/x/v2/history/toview").cards
    }

    func history(after cursor: HistoryCursor?) async throws -> HistoryDTO {
        guard isLoggedIn else { throw BiliError.notLoggedIn }
        var params = ["type": "archive", "ps": "20"]
        if let cursor {
            params["max"] = String(cursor.maxID)
            params["view_at"] = String(cursor.viewAt)
            params["business"] = cursor.business
        }
        return try await api.getJSON(HistoryDTO.self, path: "/x/web-interface/history/cursor", params: params)
    }

    func lastPlayed(_ detail: VideoDetail) async throws -> WatchRecord? {
        guard isLoggedIn else { throw BiliError.notLoggedIn }
        guard let first = detail.pages.first else { return nil }
        // Resume is optional. A slow progress lookup must not hold up playback for the default timeout.
        let data = try await api.getJSON(LastPlayDTO.self, path: "/x/player/v2",
            params: ["aid": String(detail.aid), "cid": String(first.id)], timeout: 2)
        guard let page = detail.pages.first(where: { $0.id == data.cid }) else { return nil }
        return WatchRecord(card: detail.card, cid: page.id, part: page.index, seconds: data.seconds,
                           duration: page.durationSeconds, date: Date())
    }

    func changeFavorites(aid: Int64, add: Set<Int64>, remove: Set<Int64>, account: Int64) async throws {
        guard !add.isEmpty || !remove.isEmpty else { return }
        var fields = ["rid": String(aid), "type": "2", "platform": "web"]
        if !add.isEmpty { fields["add_media_ids"] = add.sorted().map(String.init).joined(separator: ",") }
        if !remove.isEmpty { fields["del_media_ids"] = remove.sorted().map(String.init).joined(separator: ",") }
        try await postAuthenticated("/x/v3/fav/resource/deal", fields: fields, account: account)
    }

    func changeWatchLater(aid: Int64, add: Bool, account: Int64) async throws {
        try await postAuthenticated(add ? "/x/v2/history/toview/add" : "/x/v2/history/toview/del",
            fields: ["aid": String(aid)], account: account)
    }

    func deleteHistory(aid: Int64, account: Int64) async throws {
        try await postAuthenticated("/x/v2/history/delete", fields: ["kid": "archive_\(aid)"], account: account)
    }

    func postAuthenticated(_ path: String, fields: [String: String], account: Int64, referer: String? = nil,
                           jsonBody: Data? = nil, chat: Bool = false) async throws {
        try Task.checkCancellation()
        let cookies = api.cookies.snapshot
        guard currentUser?.id == account, let session = cookies["SESSDATA"], !session.isEmpty,
              let csrf = cookies["bili_jct"], !csrf.isEmpty else { throw BiliError.expired }
        if let uid = cookies["DedeUserID"], uid != String(account) { throw BiliError.expired }
        var form = fields
        form["csrf"] = csrf
        if chat {
            form["csrf_token"] = csrf
            try await api.postForm(path: path, form: form, base: Self.chatBase, referer: Self.inboxReferer,
                                   cookies: cookies, origin: Self.inboxOrigin)
        } else {
            try await api.postForm(path: path, form: form, referer: referer, cookies: cookies, jsonBody: jsonBody)
        }
    }
}
