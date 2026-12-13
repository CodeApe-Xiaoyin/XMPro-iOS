import Foundation

public final class XmlyExperience {
    private let client: XmlyClient
    private let invalid = XmlyError("invalid_home", "首页数据无效", definitive: true)

    public init(client: XmlyClient) {
        self.client = client
    }

    public func channels() async throws -> [HomeChannel] {
        let data = try await get("/lite-mobile/index/v1/subPages/\(stamp())", query: [
            "latestTheaterViewTimestamp": "0",
            "theaterDefaultMark": "0",
        ])
        var seen: Set<Int> = []
        var result: [HomeChannel] = []
        for row in try rows(data["subPages"]) {
            guard let id = integer(row["pageId"]), id > 0 else { throw invalid }
            let title = text(row["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty || !seen.insert(id).inserted { throw invalid }
            result.append(HomeChannel(pageId: id, title: title))
        }
        return result
    }

    public func home(pageId: Int, tabId: Int? = nil) async throws -> HomeContent {
        if pageId <= 0 { throw XmlyError("invalid_page", "频道无效", definitive: true) }
        var query = ["pageId": String(pageId)]
        if let tabId { query["tabId"] = String(tabId) }
        let data = try await get("/lite-mobile/index/v1/modules/\(stamp())", query: query)
        guard let modules = (data["modules"] as? [String: Any])?["list"] else { throw invalid }
        var sections: [HomeSection] = []
        var tabs: [HomeTab] = []
        var tabIds: Set<Int> = []
        for rawModule in try rows(modules) {
            let code = text(rawModule["moduleCode"])
            switch code {
            case "pageTab":
                for rawTab in try rows(rawModule["list"]) {
                    guard let id = integer(rawTab["tabId"]), id > 0 else { throw invalid }
                    let title = text(rawTab["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if title.isEmpty || !tabIds.insert(id).inserted { throw invalid }
                    tabs.append(HomeTab(tabId: id, title: title))
                }
            case "rankingLists":
                let rankings = (try rows(rawModule["list"])).sorted { a, b in
                    let aDef = (a["isDefault"] as? Bool) == true ? 1 : 0
                    let bDef = (b["isDefault"] as? Bool) == true ? 1 : 0
                    return aDef > bDef
                }
                for rawRanking in rankings {
                    let listRows = try rows(rawRanking["list"])
                    if !listRows.isEmpty {
                        sections.append(try makeSection(title: text(rawRanking["rankingListName"]), rows: listRows, ranking: true))
                    }
                }
            case "feedStream":
                var albums: [[String: Any]] = []
                for rawItem in try rows(rawModule["list"]) {
                    guard text(rawItem["itemType"]) == "ALBUM" else { continue }
                    guard let item = rawItem["item"] as? [String: Any] else { throw invalid }
                    albums.append(item)
                }
                if !albums.isEmpty {
                    sections.append(try makeSection(title: text(rawModule["title"]), rows: albums))
                }
            case "contentPool":
                let listRows = try rows(rawModule["list"])
                if !listRows.isEmpty {
                    sections.append(try makeSection(title: text(rawModule["title"]), rows: listRows))
                }
            default:
                break
            }
        }
        return HomeContent(sections: sections, tabs: tabs)
    }

    public func categories() async throws -> [HomeCategoryGroup] {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/category/allCategoryInfo",
            account: false
        )
        let rawGroups = try rows(payload["data"])
        var groups: [HomeCategoryGroup] = []
        var seenGroups: Set<Int> = []
        for rawGroup in rawGroups {
            guard let gid = integer(rawGroup["id"]), gid > 0 else { continue }
            let gname = text(rawGroup["name"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if gname.isEmpty || !seenGroups.insert(gid).inserted { continue }
            var cats: [HomeCategory] = []
            var seenCats: Set<Int> = []
            for rawCat in (try? rows(rawGroup["categories"])) ?? [] {
                guard let cid = integer(rawCat["id"]), cid > 0 else { continue }
                let display = text(rawCat["displayName"]).trimmingCharacters(in: .whitespacesAndNewlines)
                let cname = display.isEmpty ? text(rawCat["name"]).trimmingCharacters(in: .whitespacesAndNewlines) : display
                if cname.isEmpty || !seenCats.insert(cid).inserted { continue }
                var subs: [HomeSubcategory] = []
                var seenSubNames: Set<String> = []
                for rawSub in (try? rows(rawCat["subcategories"])) ?? [] {
                    guard let sid = integer(rawSub["id"]), sid > 0 else { continue }
                    let sdisplay = text(rawSub["displayValue"]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let sname = sdisplay.isEmpty ? text(rawSub["name"]).trimmingCharacters(in: .whitespacesAndNewlines) : sdisplay
                    if sname.isEmpty || !seenSubNames.insert(sname).inserted { continue }
                    subs.append(HomeSubcategory(id: sid, name: sname))
                }
                cats.append(HomeCategory(id: cid, name: cname, subcategories: subs))
            }
            if !cats.isEmpty {
                groups.append(HomeCategoryGroup(id: gid, name: gname, categories: cats))
            }
        }
        return groups
    }

    public func categoryAlbums(
        categoryId: Int,
        subcategory: String? = nil,
        sort: Int = 1,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> CategoryAlbumPage {
        if categoryId <= 0 { throw XmlyError("invalid_category", "分类无效", definitive: true) }
        try paging(page: page, size: pageSize)
        var query: [String: String] = [
            "pageNum": String(page),
            "pageSize": String(pageSize),
            "sort": String(sort),
            "categoryId": String(categoryId),
        ]
        if let sub = subcategory?.trimmingCharacters(in: .whitespacesAndNewlines), !sub.isEmpty {
            query["metadataValues"] = sub
        }
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/category/v2/albums",
            query: query,
            account: false
        )
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        let total = integer(data["total"]) ?? 0
        var albums: [Album] = []
        var stats: [String: HomeAlbumStats] = [:]
        var seen: Set<String> = []
        for row in try rows(data["albums"]) {
            let albumId = text(row["albumId"])
            guard !albumId.isEmpty,
                  let id = try? XmlyIdentifiers.identifier(albumId),
                  seen.insert(id).inserted else { continue }
            let title = text(row["albumTitle"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let artist = text(row["albumUserNickName"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let intro = text(row["intro"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawCover = text(row["albumCoverPath"])
            let cover = XmlyIdentifiers.cdnUrl(rawCover.isEmpty ? nil : rawCover)
            let trackCount = integer(row["albumTrackCount"]) ?? 0
            if let album = try? Album(
                rawId: id,
                title: title,
                artist: artist,
                intro: intro,
                coverUrl: cover,
                total: trackCount
            ) {
                albums.append(album)
                let finished = (row["isFinished"] as? Bool) == true || integer(row["isFinished"]) == 2
                stats[id] = HomeAlbumStats(playCount: longVal(row["albumPlayCount"]), finished: finished)
            }
        }
        let hasMore = !albums.isEmpty && (total <= 0 || page * pageSize < total) && page < 150
        return CategoryAlbumPage(albums: albums, stats: stats, total: total, hasMore: hasMore)
    }

    public func subscriptions(page: Int = 1, pageSize: Int = 30) async throws -> SubscriptionPage {
        try requireAccount()
        try paging(page: page, size: pageSize)
        let data = try await get(
            "/fsubscribe-web/subscribe/comprehensive/rank/\(stamp())",
            query: ["pageId": String(page), "sign": "2", "size": String(pageSize)]
        )
        var seen: Set<String> = []
        var items: [SubscriptionItem] = []
        for row in (try rows(data["albumResults"])).prefix(pageSize) {
            if text(row["albumId"]).isEmpty { continue }
            guard let album = try? makeSubscriptionAlbum(row) else { continue }
            if !seen.insert(album.id).inserted { continue }
            let updatedAt = (try? parseTime(row["lastUpdateAt"] ?? 0)) ?? 0
            items.append(SubscriptionItem(
                album: album,
                latestTitle: text(row["trackTitle"]),
                unreadCount: integer(row["unreadNum"]) ?? 0,
                updatedAt: updatedAt
            ))
        }
        let hasMore = ((data["hasMore"] as? Bool) ?? (items.count >= pageSize)) && !items.isEmpty
        return SubscriptionPage(items: items, hasMore: hasMore)
    }

    public func favorites(page: Int = 1, pageSize: Int = 30) async throws -> FavoritePage {
        try requireAccount()
        try paging(page: page, size: pageSize)
        let data = try await get(
            "/lite-mobile/like/v1/user-likes",
            query: ["pageId": String(page), "pageSize": String(pageSize)]
        )
        let maxPage = integer(data["maxPageId"]) ?? 0
        var seen: Set<String> = []
        var items: [Track] = []
        for row in (try rows(data["dataList"])).prefix(pageSize) {
            if integer(row["resourceType"]) != 1 { continue }
            let tid = text(row["trackId"]).isEmpty ? text(row["id"]) : text(row["trackId"])
            if tid.isEmpty { continue }
            guard let track = try? makeTrack(row), !track.albumKey.isEmpty else { continue }
            if !seen.insert(track.id).inserted {
                throw XmlyError("repeated_page", "收藏列表重复，请刷新后重试")
            }
            items.append(track)
        }
        let hasMore = maxPage > 0 && page < maxPage && !items.isEmpty
        return FavoritePage(items: items, hasMore: hasMore)
    }

    public func updates(before: Int64? = nil, pageSize: Int = 30) async throws -> UpdatePage {
        try requireAccount()
        try paging(page: 1, size: pageSize)
        if let before, (before <= 0 || before > 2_115_354_119_000) { throw invalid }
        var query = ["sign": "2", "size": String(pageSize)]
        if let before { query["timeline"] = String(before) }
        let data = try await get("/track-feed/v1/track-feed/dynamic/ts-\(stamp())", query: query)
        var seen: Set<String> = []
        var cursor: Int64?
        var items: [UpdateItem] = []
        for row in (try rows(data["trackResults"])).prefix(pageSize) {
            let tid = text(row["trackId"]).isEmpty ? text(row["id"]) : text(row["trackId"])
            if tid.isEmpty { continue }
            guard let timeline = longVal(row["timeline"]) else { continue }
            guard let track = try? makeTrack(row) else { continue }
            if !seen.insert(track.id).inserted {
                throw XmlyError("repeated_page", "更新列表重复，请刷新后重试")
            }
            cursor = timeline
            items.append(UpdateItem(track: track, publishedAt: longVal(row["createdAt"]) ?? timeline))
        }
        guard let hasMore = data["hasMore"] as? Bool else { throw invalid }
        if let before, let next = cursor, next >= before {
            throw XmlyError("repeated_page", "暂时无法读取更早的更新，已保留当前列表")
        }
        let nextValid = (cursor ?? 0) > 0
        return UpdatePage(items: items, hasMore: hasMore && nextValid, nextTimeline: cursor)
    }

    public func setSubscribed(albumId: String, subscribed: Bool) async throws {
        try requireAccount()
        let id = try XmlyIdentifiers.identifier(albumId)
        let path = subscribed ? "/revision/subscription/setSubscriptionAlbum" : "/revision/subscription/cancelSubscriptionAlbum"
        let payload = try await client.request(
            method: "POST",
            origin: XmlyClient.webOrigin,
            path: path,
            form: ["albumId": id],
            readOnly: false
        )
        let ret = integer(payload["ret"])
        if ret != 200 && ret != 0 { throw invalid }
    }

    public func setFavorite(track: Track, favorite: Bool) async throws {
        try requireAccount()
        let id = try XmlyIdentifiers.identifier(track.id)
        var album = track.albumKey
        if album.isEmpty {
            album = try await client.track(number: id).albumKey
        }
        if album.isEmpty {
            throw XmlyError("missing_album", "缺少专辑标识", definitive: true)
        }
        let payload = try await client.request(
            method: "POST",
            origin: XmlyClient.mobileOrigin,
            path: favorite ? "/lite-mobile/like/v1/like" : "/lite-mobile/like/v1/dislike",
            form: ["resourceId": id, "albumId": album, "resourceType": "1"],
            readOnly: false
        )
        if integer(payload["ret"]) != 0 { throw invalid }
    }

    public func profile() async throws -> UserProfile {
        try requireAccount()
        guard let uid = try client.context()["uid"] else { throw invalid }
        let payload = try await profilePayload(uid: uid)
        let counts = try? await socialCounts(uid: uid)
        let nickname = findString(in: payload, keys: ["nickname", "userName", "name", "nickName"]) ?? ""
        let avatar = findString(in: payload, keys: ["avatar", "avatarUrl", "logoPic", "smallLogo", "cover"])
        let mobile = findString(in: payload, keys: ["mobile", "phone", "mobilePhone"]) ?? ""
        if nickname.isEmpty && avatar == nil && mobile.isEmpty {
            throw XmlyError("profile_unavailable", "账号资料不可用", definitive: true)
        }
        return UserProfile(
            uid: uid,
            nickname: nickname,
            avatarUrl: XmlyIdentifiers.cdnUrl(avatar),
            intro: findString(in: payload, keys: ["personalSignature", "intro", "description"]) ?? "",
            followers: counts?.followers,
            following: counts?.following,
            subscriptions: counts?.subscriptions
        )
    }

    public func userPage(uid: String) async throws -> UserPage {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/user",
            query: ["uid": uid],
            account: false
        )
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        var albums: [Album] = []
        let pub = data["pubPageInfo"] as? [String: Any]
        let list = (pub?["pubInfoList"] as? [[String: Any]]) ?? []
        var nickname = ""
        var avatar: String? = nil
        var intro = ""
        for item in list {
            let id = integer(item["id"]) ?? 0
            if id <= 0 { continue }
            let anchorNick = text(item["anchorNickName"])
            if nickname.isEmpty { nickname = anchorNick }
            let coverPath = text(item["coverPath"])
            if avatar == nil { avatar = XmlyIdentifiers.cdnUrl(coverPath) }
            let title = text(item["title"])
            let subTitle = text(item["subTitle"])
            let trackCount = max(0, integer(item["trackCount"]) ?? 0)
            if let album = try? Album(
                rawId: String(id),
                title: title,
                artist: anchorNick,
                artistUid: uid,
                intro: subTitle,
                coverUrl: XmlyIdentifiers.cdnUrl(coverPath),
                total: trackCount
            ) {
                albums.append(album)
            }
        }
        if nickname.isEmpty || avatar == nil || intro.isEmpty {
            if let selfProfile = try? await profileOf(uid: uid) {
                if nickname.isEmpty { nickname = selfProfile.nickname }
                if avatar == nil { avatar = selfProfile.avatarUrl }
                if intro.isEmpty { intro = selfProfile.intro }
            }
        }
        return UserPage(
            uid: uid,
            nickname: nickname,
            avatarUrl: avatar,
            intro: intro,
            followers: integer((data["fansPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            following: integer((data["followingPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            albums: albums,
            totalAlbums: integer(pub?["totalCount"]) ?? 0
        )
    }

    public func userAlbums(uid: String, page: Int = 1, pageSize: Int = 30) async throws -> (albums: [Album], total: Int) {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/user/pub",
            query: [
                "uid": uid,
                "page": String(max(1, page)),
                "pageSize": String(max(1, min(pageSize, 50))),
                "keyWord": "",
                "category": "",
                "orderType": "0",
            ],
            account: false
        )
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        let list = (data["albumList"] as? [[String: Any]]) ?? []
        let total = integer(data["totalCount"]) ?? list.count
        var albums: [Album] = []
        for item in list {
            let id = integer(item["id"]) ?? 0
            if id <= 0 { continue }
            let title = text(item["title"])
            let anchorNick = text(item["anchorNickName"])
            let subTitle = text(item["subTitle"]).isEmpty ? text(item["description"]) : text(item["subTitle"])
            let coverPath = text(item["coverPath"])
            let trackCount = max(0, integer(item["trackCount"]) ?? 0)
            if let album = try? Album(
                rawId: String(id),
                title: title,
                artist: anchorNick,
                artistUid: uid,
                intro: subTitle,
                coverUrl: XmlyIdentifiers.cdnUrl(coverPath),
                total: trackCount
            ) {
                albums.append(album)
            }
        }
        return (albums, total)
    }

    private func profileOf(uid: String) async throws -> UserProfile {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/user",
            query: ["uid": uid, "includeProfile": "1"],
            account: false
        )
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        return UserProfile(
            uid: uid,
            nickname: findString(in: data, keys: ["anchorNickName", "nickname", "userName"]) ?? "",
            avatarUrl: XmlyIdentifiers.cdnUrl(findString(in: data, keys: ["coverPath", "avatar", "cover"])),
            intro: findString(in: data, keys: ["description", "intro"]) ?? ""
        )
    }

    public func following(uid: String) async throws -> [SocialUser] {
        try await socialList(uid: uid, pageKey: "followingPageInfo", listKey: "followInfoList")
    }

    public func fans(uid: String) async throws -> [SocialUser] {
        try await socialList(uid: uid, pageKey: "fansPageInfo", listKey: "fansInfoList")
    }

    private func socialList(uid: String, pageKey: String, listKey: String) async throws -> [SocialUser] {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/user",
            query: ["uid": uid],
            account: false
        )
        guard let data = payload["data"] as? [String: Any],
              let pageObj = data[pageKey] as? [String: Any],
              let list = pageObj[listKey] as? [[String: Any]] else {
            return []
        }
        var result: [SocialUser] = []
        for item in list {
            guard let id = integer(item["uid"]), id > 0 else { continue }
            let nick1 = text(item["anchorNickName"])
            let nick = nick1.isEmpty ? text(item["nickName"]) : nick1
            result.append(SocialUser(
                uid: String(id),
                nickname: nick,
                avatarUrl: XmlyIdentifiers.cdnUrl(text(item["coverPath"])),
                followers: integer(item["followerCount"]) ?? 0,
                albums: integer(item["albumCount"]) ?? 0,
                intro: text(item["description"])
            ))
        }
        return result
    }

    public func socialCounts(uid: String) async throws -> SocialCounts {
        let payload = try await client.request(
            method: "GET",
            origin: XmlyHttp.searchOrigin,
            path: "/revision/user",
            query: ["uid": uid],
            account: false
        )
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        return SocialCounts(
            following: integer((data["followingPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            followers: integer((data["fansPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            subscriptions: integer((data["subscriptionPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            albums: integer((data["pubPageInfo"] as? [String: Any])?["totalCount"]) ?? 0,
            tracks: integer((data["trackPageInfo"] as? [String: Any])?["totalCount"]) ?? 0
        )
    }

    private func profilePayload(uid: String) async throws -> [String: Any] {
        var lastError: Error?
        do {
            let p1 = try await client.request(
                method: "GET",
                origin: XmlyHttp.searchOrigin,
                path: "/revision/my/getCurrentUserInfo"
            )
            if p1["data"] is [String: Any] || p1["uid"] != nil { return p1 }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            lastError = error
        }
        do {
            let p2 = try await client.request(
                method: "GET",
                origin: XmlyClient.mobileOrigin,
                path: "/mobile-user/user/detail",
                query: ["uid": uid, "device": "android"]
            )
            if p2["data"] is [String: Any] || p2["uid"] != nil { return p2 }
        } catch {
            lastError = error
        }
        throw lastError ?? XmlyError("profile_unavailable", "账号资料不可用", definitive: true)
    }

    // MARK: - Helpers

    private func makeSection(title: String, rows: [[String: Any]], ranking: Bool = false) throws -> HomeSection {
        var albums: [Album] = []
        var stats: [String: HomeAlbumStats] = [:]
        var ids: Set<String> = []
        for row in rows {
            guard let album = try? makeAlbum(row), ids.insert(album.id).inserted else { continue }
            albums.append(album)
            let score = Double(text(row["albumScore"])).flatMap { ($0.isFinite && $0 >= 0 && $0 <= 10) ? $0 : nil }
            stats[album.id] = HomeAlbumStats(
                score: score,
                playCount: longVal(row["playCount"]),
                subscribeCount: integer(row["subscribeCount"]),
                finished: (row["isFinished"] as? Bool) == true
            )
        }
        return HomeSection(
            title: title.isEmpty ? (ranking ? "排行榜" : "推荐专辑") : title,
            albums: albums,
            isRanking: ranking,
            stats: stats
        )
    }

    private func makeAlbum(_ row: [String: Any]) throws -> Album {
        let albumId = text(row["albumId"])
        if albumId.isEmpty { throw invalid }
        let id = try XmlyIdentifiers.identifier(albumId)
        let map: [String: Any] = [
            "albumTitle": text(row["albumTitle"]),
            "albumIntro": text(row["albumIntro"]),
            "nickname": text(row["nickname"]),
            "coverLarge": text(row["coverLarge"]),
            "coverMiddle": text(row["coverMiddle"]),
            "coverSmall": text(row["coverSmall"]),
        ]
        let uidStr = text(row["uid"]).isEmpty ? text(row["anchorUid"]) : text(row["uid"])
        return try Album(
            rawId: id,
            title: text(map["albumTitle"]),
            artist: text(map["nickname"]),
            artistUid: try? XmlyIdentifiers.identifier(uidStr),
            intro: text(map["albumIntro"]),
            coverUrl: XmlyIdentifiers.coverUrl(map),
            total: integer(row["trackCount"]) ?? 0
        )
    }

    private func makeSubscriptionAlbum(_ row: [String: Any]) throws -> Album {
        let albumId = text(row["albumId"])
        if albumId.isEmpty { throw invalid }
        let map: [String: Any] = [
            "albumTitle": text(row["albumTitle"]),
            "albumIntro": text(row["albumIntro"]),
            "nickname": text(row["nickname"]),
            "coverLarge": text(row["coverLarge"]),
            "coverMiddle": text(row["coverMiddle"]),
            "coverSmall": text(row["coverSmall"]),
            "cover_url": text(row["albumCover"]),
        ]
        let uidStr = text(row["uid"]).isEmpty ? text(row["anchorUid"]) : text(row["uid"])
        return try Album(
            rawId: albumId,
            title: text(map["albumTitle"]),
            artist: text(map["nickname"]),
            artistUid: try? XmlyIdentifiers.identifier(uidStr),
            intro: text(map["albumIntro"]),
            coverUrl: XmlyIdentifiers.coverUrl(map),
            total: integer(row["trackCount"]) ?? 0
        )
    }

    private func makeTrack(_ row: [String: Any]) throws -> Track {
        let id1 = text(row["trackId"])
        let id = id1.isEmpty ? text(row["id"]) : id1
        if id.isEmpty { throw invalid }
        let aid1 = text(row["albumId"])
        let albumId = aid1.isEmpty ? text(row["album_id"]) : aid1
        let map: [String: Any] = [
            "trackId": id,
            "title": text(row["title"]),
            "nickname": text(row["nickname"]),
            "albumTitle": text(row["albumTitle"]),
            "albumId": albumId,
            "coverLarge": text(row["coverLarge"]),
            "coverMiddle": text(row["coverMiddle"]),
            "coverSmall": text(row["coverSmall"]),
            "cover_url": text(row["cover"]),
        ]
        let duration: Double
        if let n = row["duration"] as? NSNumber {
            duration = n.doubleValue
        } else if let s = row["duration"] as? String {
            duration = Double(s) ?? 0
        } else {
            duration = 0
        }
        return try Track(
            rawId: id,
            title: text(map["title"]),
            artist: text(map["nickname"]),
            album: text(map["albumTitle"]),
            albumId: albumId,
            duration: duration,
            isPaid: (row["isPaid"] as? Bool) ?? (row["paid"] as? Bool),
            isAuthorized: (row["isAuthorized"] as? Bool) ?? (row["authorized"] as? Bool),
            coverUrl: XmlyIdentifiers.coverUrl(map)
        )
    }

    private func get(_ path: String, query: [String: String]) async throws -> [String: Any] {
        let payload: [String: Any]
        if client.credentials != nil {
            payload = try await client.request(method: "GET", origin: client.mobile, path: path, query: query)
        } else {
            payload = try await client.getMobile(path, query: query)
        }
        guard let data = payload["data"] as? [String: Any] else { throw invalid }
        return data
    }

    private func requireAccount() throws {
        if client.credentials == nil {
            throw XmlyError("login_required", "登录后使用订阅、收藏和更新", definitive: true)
        }
    }

    private func paging(page: Int, size: Int) throws {
        if page < 1 || page > 10000 || size < 1 || size > 50 {
            throw XmlyError("invalid_page", "页码范围为 1..10000，每页 1..50", definitive: true)
        }
    }

    private func rows(_ value: Any?) throws -> [[String: Any]] {
        let arr: [Any]
        if let a = value as? [Any] {
            arr = a
        } else if let dict = value as? [String: Any], let list = dict["list"] as? [Any] {
            arr = list
        } else {
            return []
        }
        if arr.count > 500 { throw invalid }
        return arr.compactMap { $0 as? [String: Any] }
    }

    private func integer(_ value: Any?) -> Int? {
        guard let value, !(value is NSNull) else { return nil }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            let v = n.int64Value
            return (v >= 0 && v <= Int64(Int32.max)) ? Int(v) : nil
        }
        if let s = value as? String, let v = Int64(s), v >= 0 && v <= Int64(Int32.max) {
            return Int(v)
        }
        return nil
    }

    private func longVal(_ value: Any?) -> Int64? {
        guard let value, !(value is NSNull) else { return nil }
        let num: Int64?
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            num = n.int64Value
        } else if let s = value as? String {
            num = Int64(s)
        } else {
            num = nil
        }
        guard let v = num, v >= 0, v <= 2_115_354_119_000 else { return nil }
        return v
    }

    private func parseTime(_ value: Any?) throws -> Int64 {
        guard let num = longVal(value) else { throw invalid }
        return num
    }

    private func text(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        if let s = value as? String { return s }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        }
        return "\(value)"
    }

    private func stamp() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    private func findString(in root: [String: Any], keys: Set<String>) -> String? {
        var queue: [Any] = [root]
        var idx = 0
        var visited = 0
        while idx < queue.count && visited < 3000 {
            let node = queue[idx]
            idx += 1
            visited += 1
            if let dict = node as? [String: Any] {
                for (k, v) in dict where keys.contains(k) {
                    if let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return s
                    }
                }
                for v in dict.values where v is [String: Any] || v is [Any] {
                    queue.append(v)
                }
            } else if let arr = node as? [Any] {
                for child in arr where child is [String: Any] || child is [Any] {
                    queue.append(child)
                }
            }
        }
        return nil
    }
}
