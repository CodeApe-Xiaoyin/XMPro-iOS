import Foundation

public protocol QuotaSource {
    func quota(identity: String) async throws -> Quota
    func debit(identity: String, seconds: Int, operationId: String) async throws -> Quota
}

public final class XmlyClient: QuotaSource {
    public static let mobileOrigin = "https://mobile.ximalaya.com"
    public static let webOrigin = "https://www.ximalaya.com"
    public static let collectorOrigin = "https://xdcs-collector.ximalaya.com"
    public static let welfareOrigin = "https://m.ximalaya.com"
    public static let anonymous = "anonymous"
    public static var mainAppUA: String { XmlyUserAgent.nativeAPI }
    public static var anonymousMainAppCookie: String { XmlyUserAgent.anonymousIOSCookie }
    public static let qualities = ["m4a_128", "m4a_64", "mp3_64", "mp3_32", "m4a_24"]
    public static let maxCommentPageSize = 30
    public static let parallelPageFetch = 4
    /// 仅短窗口（45 秒）复用刚由 `report`/`config` 拿回来的精确余额，确保传给 `baseInfo` 的 `a1` 始终与服务端同步。
    private static let quotaCacheTtlMs: Int64 = 45 * 1000
    private static let quotaCacheLock = NSLock()
    private static var quotaCache: [String: Quota] = [:]

    public static func invalidateQuotaCache(for identity: String? = nil) {
        quotaCacheLock.lock()
        if let identity {
            quotaCache.removeValue(forKey: identity)
        } else {
            quotaCache.removeAll()
        }
        quotaCacheLock.unlock()
    }

    public func invalidateQuotaCache() {
        Self.invalidateQuotaCache(for: identity)
    }

    private func cachedSameDayQuota() -> Quota? {
        let nowMs = ServerClock.shared.now()
        Self.quotaCacheLock.lock()
        let cached = Self.quotaCache[identity]
        Self.quotaCacheLock.unlock()
        guard let cached else { return nil }
        guard nowMs - cached.checkedAtMs < Self.quotaCacheTtlMs else { return nil }
        guard XmlyRewards.beijingDayKey(ms: cached.checkedAtMs) == XmlyRewards.beijingDayKey(ms: nowMs) else {
            invalidateQuotaCache()
            return nil
        }
        guard cached.newDevice || cached.remainingSeconds > 0 else { return nil }
        return cached
    }

    private func storeCachedQuota(_ quota: Quota) {
        Self.quotaCacheLock.lock()
        Self.quotaCache[identity] = quota
        Self.quotaCacheLock.unlock()
    }

    private func cachedNewDeviceFlag() -> Bool {
        Self.quotaCacheLock.lock()
        let flag = Self.quotaCache[identity]?.newDevice ?? false
        Self.quotaCacheLock.unlock()
        return flag
    }

    public let http: XmlyHttp
    public let credentials: Credentials?
    public let mobile: String
    public let searchOrigin: String
    public let collector: String
    public var identity: String { credentials?.identity ?? Self.anonymous }

    public init(
        http: XmlyHttp = XmlyHttp(),
        credentials: Credentials? = nil,
        mobile: String = XmlyClient.mobileOrigin,
        searchOrigin: String = XmlyHttp.searchOrigin,
        collector: String = XmlyClient.collectorOrigin
    ) {
        self.http = http
        self.credentials = credentials
        self.mobile = mobile
        self.searchOrigin = searchOrigin
        self.collector = collector
    }

    public static func originHeaders(_ origin: String) -> [String: String] {
        if origin == collectorOrigin {
            return ["User-Agent": XmlyUserAgent.nativeAPI, "Accept": "*/*"]
        }
        return [:]
    }

    public func getMobile(_ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        try await http.get(origin: mobile, path: path, query: query)
    }

    public func request(
        method: String,
        origin: String,
        path: String,
        query: [String: String] = [:],
        form: [String: String]? = nil,
        json: [String: Any]? = nil,
        account: Bool = true,
        readOnly: Bool = true,
        signed: Bool = false,
        headers: [String: String] = [:]
    ) async throws -> [String: Any] {
        let bound = account ? credentials : nil
        if account && bound == nil {
            throw XmlyError("login_required", "请先登录", definitive: true)
        }
        var merged = Self.originHeaders(origin)
        for (k, v) in headers { merged[k] = v }
        let limit = (origin == collector) ? 8 * 1024 * 1024 : XmlyHttp.maxResponseBytes
        if method == "GET" {
            return try await http.get(
                origin: origin,
                path: path,
                query: query,
                credentials: bound,
                signed: signed,
                readOnly: readOnly,
                headers: merged,
                responseLimit: limit
            )
        } else if let form {
            return try await http.postForm(
                origin: origin,
                path: path,
                query: query,
                form: form,
                credentials: bound,
                signed: signed,
                readOnly: readOnly,
                responseLimit: limit,
                headers: merged
            )
        } else {
            return try await http.postJson(
                origin: origin,
                path: path,
                query: query,
                json: json ?? [:],
                credentials: bound,
                signed: signed,
                readOnly: readOnly,
                responseLimit: limit,
                headers: merged
            )
        }
    }

    public func mainAppCookie() -> String? {
        guard let account = credentials else { return nil }
        return "1&_token=\(account.token); 1&_device=iPhone&\(account.deviceId)&\(XmlyUserAgent.appVersion); " +
            "channel=ios-b1; impl=com.gemd.iting; appid=1463"
    }

    public func context() throws -> [String: String] {
        guard let account = credentials else {
            throw XmlyError("login_required", "历史同步需要登录", definitive: true)
        }
        let pureToken = account.token.split(separator: "&", maxSplits: 1).last.map(String.init) ?? account.token
        return [
            "uid": account.uid,
            "token": pureToken,
            "device": "android",
            "deviceId": account.deviceId,
            "version": "3.4.10",
            "channel": "and-f5",
            "impl": "com.ximalaya.ting.lite",
        ]
    }

    public func skipSegment(albumId: String) async throws -> AlbumSkipSegment? {
        let id = try XmlyIdentifiers.identifier(albumId)
        // 跳过头尾属于公开推荐接口，统一使用匿名 Cookie，避免携带真实 token 以主站 9.5.1 + iOS UA 与极速版登录态冲突
        let payload = try await http.get(
            origin: mobile,
            path: "/mobile-settings/v1/skipsegment/get/\(ServerClock.shared.now())",
            query: ["albumId": id, "isShowRecommend": "true"],
            headers: [
                "User-Agent": Self.mainAppUA,
                "Cookie": Self.anonymousMainAppCookie,
            ]
        )
        guard let data = payload["data"] as? [String: Any] else { return nil }
        let headMs = max(0, (data["headSkip"] as? NSNumber)?.intValue ?? 0)
        let tailMs = max(0, (data["tailSkip"] as? NSNumber)?.intValue ?? 0)
        let rec = data["recommendSkip"] as? [String: Any]
        let hasRecommend = (rec?["recommend"] as? Bool) == true
        let recHeadMs = max(0, (rec?["recommendHeadSkip"] as? NSNumber)?.intValue ?? 0)
        let recTailMs = max(0, (rec?["recommendHeadTail"] as? NSNumber)?.intValue ?? 0)
        return AlbumSkipSegment(
            albumId: id,
            headMs: headMs,
            tailMs: tailMs,
            recommendHeadMs: recHeadMs,
            recommendTailMs: recTailMs,
            hasRecommend: hasRecommend
        )
    }

    // MARK: - Catalogue

    public func search(query: String, kind: String = "track", page: Int = 1, pageSize: Int = 20) async throws -> SearchPage {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.count > 200 || (kind != "track" && kind != "album") {
            throw XmlyError("invalid_search", "请输入 1..200 字的关键词", definitive: true)
        }
        try paging(page: page, pageSize: pageSize)
        let payload = try await http.get(
            origin: searchOrigin,
            path: "/revision/search",
            query: [
                "kw": trimmed,
                "core": kind,
                "page": String(page),
                "rows": String(pageSize),
                "device": "iPhone",
                "condition": "relation",
                "spellchecker": "true",
            ]
        )
        guard let data = payload["data"] as? [String: Any],
              let result = data["result"] as? [String: Any],
              let response = result["response"] as? [String: Any],
              let docs = response["docs"] as? [[String: Any]] else {
            throw XmlyError("invalid_catalogue", "搜索结果无效")
        }
        var tracks: [Track] = []
        var found: [Album] = []
        for raw in docs.prefix(pageSize) {
            if kind == "album" {
                guard let idVal = raw["albumId"] ?? raw["id"],
                      let cleanId = try? XmlyIdentifiers.identifier("\(idVal)"),
                      let album = try? albumFromApi(raw, id: cleanId) else { continue }
                found.append(album)
            } else {
                if let track = trackFromApi(raw) {
                    tracks.append(track)
                }
            }
        }
        let total = (response["numFound"] as? NSNumber)?.intValue ?? docs.count
        return SearchPage(tracks: tracks, albums: found, page: page, pageSize: pageSize, total: total, kind: kind)
    }

    public func albumPageWith(
        albumId: String,
        trackId: String,
        hintOrdinal: Int? = nil,
        maxPages: Int = 60
    ) async throws -> AlbumPage? {
        let numberPart = trackId.split(separator: ":").last.map(String.init) ?? trackId
        let wanted = "xmly:\(numberPart)"
        func holds(_ page: AlbumPage) -> Bool {
            page.tracks.contains { $0.id == wanted }
        }
        if let hint = hintOrdinal, hint > 0 {
            let candidate = (hint - 1) / XmlyIdentifiers.albumPageSize + 1
            if candidate <= maxPages,
               let hit = try? await album(albumId: albumId, page: candidate),
               holds(hit) {
                return hit
            }
        }
        let first = try await album(albumId: albumId, page: 1)
        if holds(first) { return first }
        let pages = min((first.total + first.pageSize - 1) / max(1, first.pageSize), maxPages)
        var page = 2
        while page <= pages {
            let end = min(page + Self.parallelPageFetch - 1, pages)
            let batch = Array(page...end)
            let found: AlbumPage? = await withTaskGroup(of: AlbumPage?.self) { group in
                for p in batch {
                    group.addTask {
                        try? await self.album(albumId: albumId, page: p)
                    }
                }
                for await result in group {
                    if let result, holds(result) {
                        group.cancelAll()
                        return result
                    }
                }
                return nil
            }
            if let found { return found }
            page += batch.count
        }
        return nil
    }

    public func album(
        albumId: String,
        page: Int = 1,
        pageSize: Int = XmlyIdentifiers.albumPageSize,
        ascending: Bool = true
    ) async throws -> AlbumPage {
        let number = try XmlyIdentifiers.identifier(albumId)
        try paging(page: page, pageSize: pageSize, maxPageSize: XmlyIdentifiers.albumPageSize)
        let payload = try await http.get(
            origin: mobile,
            path: "/mobile/v1/album/track/v2",
            query: [
                "albumId": number,
                "pageId": String(page),
                "pageSize": String(pageSize),
                "isAsc": ascending ? "true" : "false",
                "device": "iPhone",
                "isQueryInvitationBrand": "true",
            ]
        )
        guard let data = payload["data"] as? [String: Any],
              let list = data["list"] as? [[String: Any]] else {
            throw XmlyError("invalid_catalogue", "专辑列表无效")
        }
        let totalCount = try parseTotal(data["totalCount"], message: "专辑分页总数无效")
        if let pid = data["pageId"], (try parseTotal(pid, message: "专辑分页无效")) != page {
            throw XmlyError("invalid_catalogue", "专辑分页无效")
        }
        if let psize = data["pageSize"], (try parseTotal(psize, message: "专辑分页无效")) != pageSize {
            throw XmlyError("invalid_catalogue", "专辑分页无效")
        }
        let expected = max(0, min(totalCount - (page - 1) * pageSize, pageSize))
        if list.count > pageSize || (list.isEmpty && expected > 0) {
            throw XmlyError("incomplete_catalogue", "专辑分页不完整，请刷新重试")
        }
        var seen: Set<String> = []
        var tracks: [Track] = []
        for (index, raw) in list.enumerated() {
            let idRaw = raw["trackId"] ?? raw["id"] ?? ""
            let id = try XmlyIdentifiers.identifier("\(idRaw)")
            if !seen.insert(id).inserted {
                throw XmlyError("duplicate_page", "专辑声音重复，请刷新重试")
            }
            let position = (page - 1) * pageSize + index + 1
            let official: Int? = ascending ? position : (totalCount > 0 ? totalCount - position + 1 : nil)
            if let track = trackFromApi(raw, albumId: number, officialPosition: official) {
                tracks.append(track)
            }
        }
        var albumMap = (payload["album"] as? [String: Any]) ?? data
        let detail = await albumDetail(number)
        for (k, v) in detail { albumMap[k] = v }
        var parsedAlbum = try albumFromApi(albumMap, id: number, total: totalCount)
        let resolvedTitle = parsedAlbum.title.isEmpty
            ? (tracks.first(where: { !$0.album.isEmpty })?.album ?? "")
            : parsedAlbum.title
        let resolvedArtist = parsedAlbum.artist.isEmpty
            ? (tracks.first(where: { !$0.artist.isEmpty })?.artist ?? "")
            : parsedAlbum.artist
        let resolvedArtistUid = parsedAlbum.artistUid
            ?? tracks.first(where: { $0.artistUid != nil })?.artistUid
        let resolvedCover = parsedAlbum.coverUrl ?? tracks.first(where: { $0.coverUrl != nil })?.coverUrl
        if resolvedTitle != parsedAlbum.title ||
            resolvedArtist != parsedAlbum.artist ||
            resolvedArtistUid != parsedAlbum.artistUid ||
            resolvedCover != parsedAlbum.coverUrl {
            parsedAlbum = try Album(
                rawId: parsedAlbum.id,
                title: resolvedTitle,
                artist: resolvedArtist,
                artistUid: resolvedArtistUid,
                intro: parsedAlbum.intro,
                coverUrl: resolvedCover,
                total: parsedAlbum.total
            )
        }
        // `/mobile/v1/album/track/v2` 的分集对象通常不含 albumTitle，统一将专辑名/主播/封面回填到每条 Track
        if !parsedAlbum.title.isEmpty || !parsedAlbum.artist.isEmpty || parsedAlbum.coverUrl != nil {
            tracks = tracks.map { t in
                guard t.album.isEmpty || t.artist.isEmpty || t.coverUrl == nil || t.artistUid == nil else {
                    return t
                }
                return (try? Track(
                    rawId: t.id,
                    title: t.title,
                    artist: t.artist.isEmpty ? parsedAlbum.artist : t.artist,
                    artistUid: t.artistUid ?? parsedAlbum.artistUid,
                    album: t.album.isEmpty ? parsedAlbum.title : t.album,
                    albumId: t.albumKey.isEmpty ? parsedAlbum.id : t.albumKey,
                    duration: t.duration,
                    orderNo: t.orderNo,
                    episode: t.episode,
                    officialPosition: t.officialPosition,
                    direction: t.direction,
                    audioExt: t.audioExt,
                    isPaid: t.isPaid,
                    isAuthorized: t.isAuthorized,
                    coverUrl: t.coverUrl ?? parsedAlbum.coverUrl,
                    intro: t.intro
                )) ?? t
            }
        }
        return AlbumPage(album: parsedAlbum, tracks: tracks, page: page, pageSize: pageSize, total: totalCount)
    }

    public func albumTrackCount(albumId: String) async -> Int {
        guard let id = try? XmlyIdentifiers.identifier(albumId), !id.isEmpty else { return 0 }
        guard let payload = try? await http.get(
            origin: mobile,
            path: "/mobile/v1/album/track/v2",
            query: [
                "albumId": id,
                "pageId": "1",
                "pageSize": "1",
                "isAsc": "true",
                "device": "iPhone",
            ]
        ),
        let data = payload["data"] as? [String: Any] else {
            return 0
        }
        if let n = data["totalCount"] as? NSNumber { return n.intValue }
        if let s = data["totalCount"] as? String { return Int(s.trimmingCharacters(in: .whitespaces)) ?? 0 }
        return 0
    }

    private func albumDetail(_ albumId: String) async -> [String: Any] {
        // 并发请求移动端详情（保留纯文本简介与主播资料）和网页简洁详情（提供官方真实专辑海报封面，
        // 避免 /mobile-album/album/detail 省略封面字段时被第 1 集单集配图顶替）
        async let mobileReq: [String: Any]? = try? await http.get(
            origin: mobile,
            path: "/mobile-album/album/detail",
            query: ["albumId": albumId, "device": "iPhone"]
        )
        async let webSimpleReq: [String: Any]? = try? await http.get(
            origin: XmlyHttp.searchOrigin,
            path: "/revision/album/v1/simple",
            query: ["albumId": albumId]
        )

        let mobilePayload = await mobileReq
        let webPayload = await webSimpleReq

        var plain: [String: Any] = [:]
        if let data = mobilePayload?["data"] as? [String: Any] {
            if let info = data["album"] as? [String: Any] {
                plain = info
            }
            if let user = data["user"] as? [String: Any] {
                if let nick = user["nickname"] as? String, !nick.isEmpty { plain["nickname"] = nick }
                if let avatar = user["avatar"] as? String, !avatar.isEmpty { plain["avatar"] = avatar }
                if let uid = user["uid"] { plain["uid"] = uid }
            }
            if let detail = data["detail"] as? [String: Any],
               let intro = detail["intro"] as? String, !intro.isEmpty {
                plain["intro"] = intro
            }
            if let title = plain["title"] as? String, !title.isEmpty {
                plain["albumTitle"] = title
            }
        }

        if let webData = webPayload?["data"] as? [String: Any],
           let mainInfo = webData["albumPageMainInfo"] as? [String: Any] {
            if let rawCover = mainInfo["cover"] as? String,
               !rawCover.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               XmlyIdentifiers.coverUrl(plain) == nil {
                plain["coverLarge"] = rawCover
                plain["cover"] = rawCover
            }
            if stringVal(plain["albumTitle"]).isEmpty,
               let title = mainInfo["albumTitle"] as? String, !title.isEmpty {
                plain["albumTitle"] = title
            }
            if plain["uid"] == nil, let anchorUid = mainInfo["anchorUid"] {
                plain["uid"] = anchorUid
            }
            if stringVal(plain["intro"]).isEmpty,
               let shortIntro = mainInfo["shortIntro"] as? String, !shortIntro.isEmpty {
                plain["intro"] = shortIntro
            }
        }
        return plain
    }

    // MARK: - Track & Comments

    public func track(number: String) async throws -> Track {
        let id = try XmlyIdentifiers.identifier(number)
        let map = try await trackInfoMap(id: id)
        guard let track = trackFromApi(map) else {
            throw XmlyError("missing_track", "声音信息缺失")
        }
        return track
    }

    public func trackComments(number: String, page: Int = 1, pageSize: Int = 20) async throws -> CommentPage {
        let id = try XmlyIdentifiers.identifier(number)
        let size = max(1, min(pageSize, Self.maxCommentPageSize))
        try paging(page: page, pageSize: size, maxPageSize: Self.maxCommentPageSize)

        // 评论/弹幕属于公开读接口，统一走匿名 Cookie，避免每切一集都用真实 token 发主站 9.5.1 + iOS UA 请求
        if let payload = try? await http.get(
            origin: mobile,
            path: "/comment-mobile/v1/track/comment",
            query: [
                "trackId": id,
                "pageId": String(page),
                "pageSize": String(size),
            ],
            headers: [
                "User-Agent": Self.mainAppUA,
                "Cookie": Self.anonymousMainAppCookie,
            ]
        ) {
            let commentNode = (payload["comment"] as? [String: Any]) ?? [:]
            let list = (commentNode["list"] as? [[String: Any]]) ?? []
            let comments = list.compactMap { commentFromApi($0) }
            let total = (commentNode["totalCount"] as? NSNumber)?.intValue ?? comments.count
            let mobilePage = CommentPage(
                comments: comments,
                page: max(1, (commentNode["pageId"] as? NSNumber)?.intValue ?? page),
                totalPages: (commentNode["maxPageId"] as? NSNumber)?.intValue ?? 0,
                total: total
            )
            if !mobilePage.comments.isEmpty || mobilePage.total > 0 {
                return mobilePage
            }
        }

        let payload = try await request(
            method: "GET",
            origin: searchOrigin,
            path: "/revision/comment/queryComments",
            query: ["trackId": id, "page": String(page), "pageSize": String(size)],
            account: false,
            readOnly: true
        )
        let data = (payload["data"] as? [String: Any]) ?? [:]
        let list = (data["comments"] as? [[String: Any]]) ?? []
        let comments = list.compactMap { commentFromApi($0) }
        return CommentPage(
            comments: comments,
            page: (data["currentPage"] as? NSNumber)?.intValue ?? page,
            totalPages: (data["totalPage"] as? NSNumber)?.intValue ?? 0,
            total: (data["totalComment"] as? NSNumber)?.intValue ?? comments.count
        )
    }

    public func resolve(number: String, quality: String = "auto", knownPaid: Bool? = nil) async throws -> ResolvedAudio {
        let requested = (quality == "auto") ? "auto" : quality.lowercased()
        if requested != "auto" && !Self.qualities.contains(requested) {
            throw XmlyError("invalid_quality", "音质设置无效", definitive: true)
        }
        let id = try XmlyIdentifiers.identifier(number)
        var info: [String: Any]
        var requiresReward = false

        // 已知收费剧集且已有同日有效听时缓存时，直接携带 a1 一次拿到授权链接，避免每集连打 2 次 baseInfo + 1 次 config
        if knownPaid == true, let account = credentials, !account.uid.isEmpty, let cached = cachedSameDayQuota() {
            requiresReward = true
            do {
                info = try await trackInfoMap(id: id, reward: cached)
                let stillPreview = (info["isPreview"] as? Bool) == true || (info["isTrial"] as? Bool) == true
                if stillPreview {
                    invalidateQuotaCache()
                    let fresh = try await activity(name: "config", seconds: nil)
                    if !fresh.newDevice && fresh.remainingSeconds <= 0 {
                        throw XmlyError("insufficient_quota", "听时不足，请前往官方 App 或在设置中领取听时", definitive: true)
                    }
                    info = try await trackInfoMap(id: id, reward: fresh)
                }
            } catch let error as XmlyError where error.code == "permission_denied" || error.code == "quota_rejected" {
                invalidateQuotaCache()
                let fresh = try await activity(name: "config", seconds: nil)
                if !fresh.newDevice && fresh.remainingSeconds <= 0 {
                    throw XmlyError("insufficient_quota", "听时不足，请前往官方 App 或在设置中领取听时", definitive: true)
                }
                info = try await trackInfoMap(id: id, reward: fresh)
            }
            if (info["isPaid"] as? Bool) == false || (info["isAuthorized"] as? Bool) == true {
                requiresReward = false
            }
        } else {
            info = try await trackInfoMap(id: id)
            let isPaid = (info["isPaid"] as? Bool)
            let isAuthorized = (info["isAuthorized"] as? Bool)
            if isPaid != false && isAuthorized != true {
                guard let account = credentials else {
                    throw XmlyError("login_required", "请先导入极速版登录信息", definitive: true)
                }
                if account.uid.isEmpty {
                    throw XmlyError("login_required", "请先登录", definitive: true)
                }
                let cached = cachedSameDayQuota()
                let usedCachedQuota = (cached != nil)
                let current: Quota
                if let cached {
                    current = cached
                } else {
                    current = try await activity(name: "config", seconds: nil)
                }
                if !current.newDevice && current.remainingSeconds <= 0 {
                    throw XmlyError("insufficient_quota", "听时不足，请前往官方 App 或在设置中领取听时", definitive: true)
                }
                requiresReward = true
                do {
                    info = try await trackInfoMap(id: id, reward: current)
                    let stillPreview = (info["isPreview"] as? Bool) == true || (info["isTrial"] as? Bool) == true
                    if usedCachedQuota && stillPreview {
                        invalidateQuotaCache()
                        let fresh = try await activity(name: "config", seconds: nil)
                        if !fresh.newDevice && fresh.remainingSeconds <= 0 {
                            throw XmlyError("insufficient_quota", "听时不足，请前往官方 App 或在设置中领取听时", definitive: true)
                        }
                        info = try await trackInfoMap(id: id, reward: fresh)
                    }
                } catch let error as XmlyError where usedCachedQuota && (error.code == "permission_denied" || error.code == "quota_rejected") {
                    invalidateQuotaCache()
                    let fresh = try await activity(name: "config", seconds: nil)
                    if !fresh.newDevice && fresh.remainingSeconds <= 0 {
                        throw XmlyError("insufficient_quota", "听时不足，请前往官方 App 或在设置中领取听时", definitive: true)
                    }
                    info = try await trackInfoMap(id: id, reward: fresh)
                }
                if (info["isPaid"] as? Bool) == false || (info["isAuthorized"] as? Bool) == true {
                    requiresReward = false
                }
            }
        }
        if (info["isPreview"] as? Bool) == true || (info["isTrial"] as? Bool) == true {
            throw XmlyError("preview_only", "仅获得试听音频，不能播放完整声音", definitive: true)
        }

        var candidates: [String: String] = [:]
        func add(type: String, value: Any?, encrypted: Bool) throws {
            guard let text = value as? String, !text.isEmpty, candidates[type] == nil else { return }
            let decoded: String
            if encrypted && !text.hasPrefix("http://") && !text.hasPrefix("https://") {
                decoded = try XmlyCrypto.decrypt(text, key: XmlyCrypto.playKey)
            } else {
                decoded = text
            }
            candidates[type] = try XmlyIdentifiers.mediaUri(decoded)
        }

        let accountPresent = credentials != nil
        if !accountPresent || candidates.isEmpty {
            try add(type: "mp3_64", value: info["playUrl64"], encrypted: true)
            try add(type: "mp3_32", value: info["playUrl32"], encrypted: true)
        }
        if accountPresent {
            let rawList = info["playUrlList"]
            let items: [[String: Any]]?
            if let str = rawList as? String {
                guard let data = str.data(using: .utf8),
                      let parsed = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                    throw XmlyError("invalid_media", "音频列表格式无效")
                }
                items = parsed
            } else if let arr = rawList as? [[String: Any]] {
                items = arr
            } else if rawList == nil || rawList is NSNull {
                items = nil
            } else {
                throw XmlyError("invalid_media", "音频列表格式无效")
            }
            if let items {
                for item in items {
                    let type = ((item["type"] as? String) ?? "").lowercased()
                    guard Self.qualities.contains(type) else { continue }
                    try add(type: type, value: item["url"], encrypted: true)
                }
            }
        }
        if candidates.isEmpty {
            throw XmlyError("permission_denied", "当前没有获得完整音频地址，请检查听时与版权权限", definitive: true)
        }
        let chosen: String
        if requested != "auto", candidates[requested] != nil {
            chosen = requested
        } else {
            chosen = Self.qualities.first(where: { candidates[$0] != nil }) ?? candidates.keys.first!
        }
        guard let track = trackFromApi(info) else {
            throw XmlyError("missing_track", "声音信息缺失")
        }
        var url = candidates[chosen]!
        if !url.contains(".xmcdn.com/") {
            let redirected = await http.followRedirect(url)
            url = try XmlyIdentifiers.mediaUri(redirected)
        }
        return ResolvedAudio(
            url: url,
            requiresReward: requiresReward,
            track: track,
            actualQuality: chosen,
            accountIdentity: identity
        )
    }

    private func trackInfoMap(id: String, reward: Quota? = nil) async throws -> [String: Any] {
        guard let account = credentials else {
            let payload = try await http.get(
                origin: mobile,
                path: "/mobile/track/\(id)",
                query: ["device": "android"]
            )
            let node = (payload["data"] as? [String: Any]) ?? payload
            return try matchingInfo(node, id: id)
        }
        var params: [String: Any] = ["device": "android", "trackId": id]
        if let reward {
            let a1 = reward.newDevice ? "1" : String(max(0, min(reward.remainingSeconds, XmlyIdentifiers.maxUsageSeconds)))
            params["a1"] = a1
            params["a2"] = String(ServerClock.shared.now())
            params["a3"] = "0"
        }
        let paramsData = try JSONSerialization.data(withJSONObject: params, options: [])
        let paramsJson = String(data: paramsData, encoding: .utf8) ?? "{}"
        let encrypted = try XmlyCrypto.encrypt(paramsJson, key: XmlyCrypto.playKey)
        let payload = try await http.postJson(
            origin: mobile,
            path: "/fmobile-track/fmobile/track/v2/baseInfo",
            json: ["data": encrypted],
            credentials: account,
            signed: true,
            readOnly: true
        )
        guard let body = payload["data"] as? String else {
            throw XmlyError("invalid_authorization", "授权声音信息无效")
        }
        let plainText = try XmlyCrypto.decrypt(body, key: XmlyCrypto.playKey)
        guard let plainData = plainText.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: plainData) as? [String: Any] else {
            throw XmlyError("invalid_authorization", "授权声音信息无效")
        }
        var infoAny = decoded["trackInfo"]
        if let str = infoAny as? String, let d = str.data(using: .utf8) {
            infoAny = try? JSONSerialization.jsonObject(with: d)
        }
        guard let objectInfo = infoAny as? [String: Any] else {
            throw XmlyError("invalid_authorization", "授权声音信息无效")
        }
        return try matchingInfo(objectInfo, id: id)
    }

    private func matchingInfo(_ data: [String: Any], id: String) throws -> [String: Any] {
        let returned = "\(data["trackId"] ?? data["id"] ?? "")"
        if !returned.isEmpty, (try? XmlyIdentifiers.identifier(returned)) != id {
            throw XmlyError("id_mismatch", "声音信息不匹配")
        }
        return data
    }

    // MARK: - Billing / Quota

    public func quota(identity: String) async throws -> Quota {
        try await activity(name: "config", seconds: nil)
    }

    public func debit(identity: String, seconds: Int, operationId: String) async throws -> Quota {
        if seconds < 1 {
            throw XmlyError("invalid_duration", "听时必须为正整数秒", definitive: true)
        }
        return try await activity(name: "report", seconds: seconds)
    }

    public func quotaDiagnostics() async throws -> String {
        guard let account = credentials else {
            throw XmlyError("login_required", "请先登录", definitive: true)
        }
        let params: [String: String] = [
            "deviceId": account.deviceId,
            "timestamp": String(ServerClock.shared.now()),
            "uid": account.uid,
        ]
        var body: [String: Any] = [:]
        for (k, v) in params where k != "uid" { body[k] = v }
        body["signature"] = XmlyCrypto.activitySignature(params)
        let payload = try await http.postJson(
            origin: mobile,
            path: "/lite-mobile/audi/func/v1/config",
            json: body,
            credentials: account,
            readOnly: true
        )
        var lines: [String] = []
        lines.append("ret=\(payload["ret"] ?? "")  msg=\(payload["msg"] ?? "")")
        lines.append("uid=\(account.uid)  device=\(account.deviceId.suffix(6))")
        guard let data = payload["data"] as? [String: Any] else {
            lines.append("data 为空")
            return lines.joined(separator: "\n")
        }
        lines.append("data 字段：")
        for key in data.keys.sorted() {
            let raw = data[key]
            if let str = raw as? String {
                if let plain = try? XmlyCrypto.decrypt(str, key: XmlyCrypto.durationKey) {
                    lines.append("  \(key) = \(plain)")
                } else {
                    lines.append("  \(key) = (未按听时密钥解出) \(str.prefix(48))")
                }
            } else {
                lines.append("  \(key) = \(raw ?? "null")")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func activity(name: String, seconds: Int?) async throws -> Quota {
        guard let account = credentials else {
            throw XmlyError("login_required", "请先登录", definitive: true)
        }
        let nowMs = ServerClock.shared.now()
        var params: [String: String] = [
            "deviceId": account.deviceId,
            "timestamp": String(nowMs),
            "uid": account.uid,
        ]
        if let seconds { params["duration"] = String(seconds) }
        let signature = XmlyCrypto.activitySignature(params)
        var body: [String: Any] = [:]
        for (k, v) in params where k != "uid" { body[k] = v }
        body["signature"] = signature
        let payload = try await http.postJson(
            origin: mobile,
            path: "/lite-mobile/audi/func/v1/\(name)",
            json: body,
            credentials: account,
            readOnly: name == "config"
        )
        guard let data = payload["data"] as? [String: Any] else {
            throw XmlyError("invalid_quota", "听时信息缺失或已过期")
        }
        func decodeField(_ field: String) throws -> String {
            guard let raw = data[field] as? String else {
                throw XmlyError("invalid_quota", "听时信息缺失或已过期")
            }
            let plain = try XmlyCrypto.decrypt(raw, key: XmlyCrypto.durationKey)
            guard let divider = plain.lastIndex(of: "|") else {
                throw XmlyError("invalid_quota", "听时信息缺失或已过期")
            }
            let stampStr = String(plain[plain.index(after: divider)...])
            guard let stamp = Int64(stampStr), abs(ServerClock.shared.now() - stamp) < 180_000 else {
                throw XmlyError("invalid_quota", "听时信息缺失或已过期")
            }
            return String(plain[..<divider])
        }
        var newDevice = false
        if name == "config" {
            let flag = try decodeField("newDevice")
            if flag != "true" && flag != "false" {
                throw XmlyError("invalid_quota", "设备授权信息无效")
            }
            newDevice = (flag == "true")
        } else {
            newDevice = cachedNewDeviceFlag()
        }
        let remaining: Int
        if newDevice && data["availableListenDuration"] == nil {
            remaining = 0
        } else {
            let valStr = try decodeField("availableListenDuration")
            guard let num = Int(valStr), num >= 0 else {
                throw XmlyError("invalid_quota", "听时余额无效")
            }
            // 服务端对新设备或特殊状态可能返回 Java Long.MAX_VALUE (9223372036854775807)，统一钳制到单日 24h 上限避免溢出
            remaining = min(num, XmlyIdentifiers.maxUsageSeconds)
        }
        let quota = Quota(remainingSeconds: remaining, newDevice: newDevice, checkedAtMs: ServerClock.shared.now())
        storeCachedQuota(quota)
        return quota
    }

    // MARK: - Helpers

    private func paging(page: Int, pageSize: Int, maxPageSize: Int = 50) throws {
        if page < 1 || page > 10000 || pageSize < 1 || pageSize > maxPageSize {
            throw XmlyError("invalid_page", "页码范围为 1..10000，每页 1..\(maxPageSize)", definitive: true)
        }
    }

    private func parseTotal(_ value: Any?, message: String) throws -> Int {
        let number: Double?
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            number = n.doubleValue
        } else if let s = value as? String {
            number = Double(s)
        } else {
            number = nil
        }
        guard let num = number, num.isFinite, num >= 0, floor(num) == num else {
            throw XmlyError("invalid_page", message)
        }
        return Int(num)
    }

    private func albumFromApi(_ raw: [String: Any], id: String, total: Int = 0) throws -> Album {
        let title = stringVal(raw["albumTitle"] ?? raw["album_title"] ?? raw["title"])
        let artist = stringVal(raw["nickname"] ?? raw["artist"])
        let uidRaw = stringVal(raw["uid"] ?? raw["anchorUid"] ?? raw["anchorId"])
        let artistUid = (try? XmlyIdentifiers.identifier(uidRaw))
        let intro = stringVal(raw["intro"])
        return try Album(
            rawId: id,
            title: title,
            artist: artist,
            artistUid: artistUid,
            intro: intro,
            coverUrl: XmlyIdentifiers.coverUrl(raw),
            total: total
        )
    }

    private func commentFromApi(_ raw: [String: Any]) -> Comment? {
        let content = stringVal(raw["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty { return nil }
        let repliesRaw = (raw["replies"] as? [[String: Any]]) ?? []
        let nested = repliesRaw.compactMap { commentFromApi($0) }
        let idStr = stringVal(raw["id"])
        let uidStr = stringVal(raw["uid"])
        let rawAvatar = stringVal(raw["smallHeader"])
        var avatar: String? = nil
        if !rawAvatar.isEmpty {
            let norm = rawAvatar.hasPrefix("//") ? "https:" + rawAvatar : rawAvatar
            if norm.hasPrefix("https://") { avatar = norm }
        }
        return Comment(
            id: idStr,
            uid: uidStr,
            nickname: stringVal(raw["nickname"]),
            avatarUrl: avatar,
            content: content,
            createdAt: stringVal(raw["createAt"]),
            likes: (raw["likes"] as? NSNumber)?.intValue ?? 0,
            replyCount: (raw["replyCount"] as? NSNumber)?.intValue ?? 0,
            replies: nested
        )
    }

    private func trackFromApi(
        _ raw: [String: Any],
        albumId: String = "",
        officialPosition: Int? = nil
    ) -> Track? {
        let id = stringVal(raw["trackId"] ?? raw["id"])
        if id.isEmpty { return nil }
        let resolvedAlbum = albumId.isEmpty ? stringVal(raw["albumId"] ?? raw["album_id"]) : albumId
        let duration: Double
        if let n = raw["duration"] as? NSNumber {
            duration = n.doubleValue
        } else if let s = raw["duration"] as? String {
            duration = Double(s) ?? 0
        } else {
            duration = 0
        }
        let isPaid = (raw["isPaid"] as? Bool) ?? (raw["is_paid"] as? Bool)
        let isAuthorized = raw["isAuthorized"] as? Bool
        let direction = (raw["direction"] as? NSNumber)?.intValue ?? 0
        let ext = (raw["ext"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let userInfo = raw["userInfo"] as? [String: Any]
        let artist = stringVal(raw["nickname"] ?? userInfo?["nickname"] ?? raw["artist"])
        let uidRaw = stringVal(raw["uid"] ?? raw["anchorUid"] ?? raw["anchorId"] ?? userInfo?["uid"])
        let artistUid = (try? XmlyIdentifiers.identifier(uidRaw))
        return try? Track(
            rawId: id,
            title: stringVal(raw["title"]),
            artist: artist,
            artistUid: artistUid,
            album: stringVal(raw["albumTitle"] ?? raw["album_title"]),
            albumId: resolvedAlbum,
            duration: duration,
            orderNo: XmlyIdentifiers.positive(raw["orderNo"] ?? raw["orderNum"] ?? raw["order_no"]),
            episode: XmlyIdentifiers.positive(raw["episode"]),
            officialPosition: officialPosition,
            direction: direction,
            audioExt: ext,
            isPaid: isPaid,
            isAuthorized: isAuthorized,
            coverUrl: XmlyIdentifiers.coverUrl(raw),
            intro: stringVal(raw["intro"])
        )
    }

    private func stringVal(_ raw: Any?) -> String {
        guard let raw, !(raw is NSNull) else { return "" }
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        }
        return "\(raw)"
    }
}
