import Foundation

public struct TingyouAlbum: Equatable, Identifiable {
    public let id: String
    public let title: String
    public let coverUrl: String?
    public let author: String
    public let teller: String
    public let category: String
    public let typeName: String
    public let count: Int
    public let status: Int
    public let intro: String

    public init(
        id: String,
        title: String,
        coverUrl: String? = nil,
        author: String = "",
        teller: String = "",
        category: String = "",
        typeName: String = "",
        count: Int = 0,
        status: Int = 0,
        intro: String = ""
    ) {
        self.id = id
        self.title = title
        self.coverUrl = coverUrl
        self.author = author
        self.teller = teller
        self.category = category
        self.typeName = typeName
        self.count = count
        self.status = status
        self.intro = intro
    }
}

public struct TingyouChapter: Equatable, Identifiable {
    public let id: String
    public let index: Int
    public let title: String
    public let duration: Double

    public init(id: String, index: Int, title: String, duration: Double = 0) {
        self.id = id
        self.index = index
        self.title = title
        self.duration = max(0, duration)
    }
}

/// 听友听书（tingyou.fm）备用音频源客户端与智能资源匹配引擎。
/// 完整实现双 Origin 容灾、有界 LRU 专辑/章节缓存、专辑+演播+集数多维评分识别。
public final class TingyouClient {
    public static let defaultBase = "https://api-preview.toulaopao.cc/api/h5/listening"
    public static let origins = ["https://www.tingyou.fm", "https://fmfm.tingyou.fm"]
    private static let maxResponseBytes = 8 * 1024 * 1024
    private static let maxAlbumCacheEntries = 32
    private static let maxChapterAlbumsCached = 4
    private static let missCacheTtlSeconds: TimeInterval = 3 * 60

    private let baseUrl: String
    private let lock = NSLock()
    private var sessionId: String
    private var session: URLSession
    private var preferredOriginIndex: Int = 0

    private struct CachedMatch {
        let candidates: [TingyouAlbum]
        let cachedAt: Date
    }

    private struct CachedChapters {
        let chapters: [TingyouChapter]
        var lastUsedAt: Date
    }

    private var albumMatchCache: [String: CachedMatch] = [:]
    private var chaptersCache: [String: CachedChapters] = [:]

    public init(baseUrl: String = TingyouClient.defaultBase) {
        self.baseUrl = baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.sessionId = XmlyCrypto.randomUUIDv4()
        self.session = Self.makeSession()
    }

    deinit {
        session.invalidateAndCancel()
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 18
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }

    public func resetConnections() {
        let old: URLSession = lock.withLock {
            let prev = session
            session = Self.makeSession()
            sessionId = XmlyCrypto.randomUUIDv4()
            return prev
        }
        old.invalidateAndCancel()
    }

    public func purgeCaches(keepingAlbumKey: String? = nil) {
        lock.withLock {
            if let keepingAlbumKey, !keepingAlbumKey.isEmpty {
                let prefix = "\(keepingAlbumKey)|"
                let keptEntries = albumMatchCache.filter { key, _ in
                    key == keepingAlbumKey || key.hasPrefix(prefix)
                }
                let keepIds = Set(keptEntries.values.flatMap { $0.candidates.map { $0.id } })
                albumMatchCache = keptEntries
                chaptersCache = chaptersCache.filter { keepIds.contains($0.key) }
            } else {
                albumMatchCache.removeAll()
                chaptersCache.removeAll()
            }
        }
    }

    public static func streamHeaders(origin: String = origins[0]) -> [String: String] {
        [
            "User-Agent": XmlyUserAgent.mobileWeb,
            "Origin": origin,
            "Referer": "\(origin)/",
        ]
    }

    private func apiHeaders(origin: String, isPost: Bool) -> [String: String] {
        let tz = TimeZone.current.identifier.isEmpty ? "Asia/Shanghai" : TimeZone.current.identifier
        let sid = lock.withLock { sessionId }
        var h: [String: String] = [
            "Accept": "application/json",
            "User-Agent": XmlyUserAgent.mobileWeb,
            "x-listening-session": sid,
            "x-listening-timezone": tz,
            "Origin": origin,
            "Referer": "\(origin)/",
        ]
        if isPost {
            h["Content-Type"] = "application/json"
        }
        return h
    }

    // MARK: - Low-level HTTP with Dual Origin Failover

    private func requestJson(
        method: String,
        path: String,
        query: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> [String: Any] {
        let cleanPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let urlString = "\(baseUrl)/\(cleanPath)"
        guard var components = URLComponents(string: urlString) else {
            throw XmlyError("tingyou_invalid_url", "听友源请求地址无效", definitive: true)
        }
        if !query.isEmpty {
            components.queryItems = query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) }
        }
        guard let url = components.url else {
            throw XmlyError("tingyou_invalid_url", "听友源请求地址无效", definitive: true)
        }

        let bodyData: Data?
        if let body {
            guard JSONSerialization.isValidJSONObject(body) else {
                throw XmlyError("tingyou_invalid_payload", "听友源请求参数无效", definitive: true)
            }
            bodyData = try JSONSerialization.data(withJSONObject: body, options: [])
        } else {
            bodyData = nil
        }

        var lastError: Error?
        let (activeSession, startIdx): (URLSession, Int) = lock.withLock { (session, preferredOriginIndex) }
        let orderedIndices = (0..<Self.origins.count).map { (startIdx + $0) % Self.origins.count }

        for (step, originIdx) in orderedIndices.enumerated() {
            try Task.checkCancellation()
            let origin = Self.origins[originIdx]
            var req = URLRequest(url: url)
            req.httpMethod = method
            for (k, v) in apiHeaders(origin: origin, isPost: method == "POST") {
                req.setValue(v, forHTTPHeaderField: k)
            }
            req.httpBody = bodyData

            do {
                let (data, response) = try await activeSession.data(for: req)
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse else {
                    throw XmlyError("network", "听友源响应无效")
                }
                if http.statusCode == 429 {
                    let retrySec = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? 300
                    throw XmlyError("rate_limited", "听友源请求频繁，请稍后再试", retryAfter: max(60, retrySec), definitive: true)
                }
                if http.statusCode == 404 || http.statusCode >= 500 {
                    throw XmlyError("http_error", "听友源 HTTP \(http.statusCode)")
                }
                guard (200...299).contains(http.statusCode) else {
                    throw XmlyError("http_error", "听友源 HTTP \(http.statusCode)", definitive: http.statusCode == 400 || http.statusCode == 403)
                }
                guard data.count <= Self.maxResponseBytes else {
                    throw XmlyError("response_too_large", "听友源返回过大")
                }
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw XmlyError("invalid_json", "听友源返回非 JSON 数据")
                }
                if let detail = obj["detail"] as? String,
                   !detail.isEmpty,
                   detail != "成功",
                   obj["items"] == nil,
                   obj["data"] == nil,
                   obj["results"] == nil,
                   obj["chapters"] == nil,
                   obj["play_url"] == nil {
                    throw XmlyError("tingyou_error", detail, definitive: true)
                }
                lock.withLock { preferredOriginIndex = originIdx }
                return obj
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlErr as URLError where urlErr.code == .cancelled {
                throw CancellationError()
            } catch {
                lastError = error
                let isLastOrigin = (step == orderedIndices.count - 1)
                if isLastOrigin { throw error }
                if let xmErr = error as? XmlyError, xmErr.definitive {
                    throw error
                }
            }
        }
        throw lastError ?? XmlyError("network", "听友源请求失败")
    }

    // MARK: - API Operations

    public func search(keyword: String, page: Int = 1) async throws -> [TingyouAlbum] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let obj = try await requestJson(
            method: "POST",
            path: "search",
            body: ["keyword": trimmed, "page": max(1, page)]
        )
        let rawList = (obj["results"] as? [[String: Any]]) ?? (obj["items"] as? [[String: Any]]) ?? []
        return rawList.compactMap(Self.parseAlbum)
    }

    public func album(id: String) async throws -> TingyouAlbum {
        let obj = try await requestJson(method: "GET", path: "album/\(id)")
        guard let parsed = Self.parseAlbum(obj) else {
            throw XmlyError("tingyou_not_found", "未找到听友专辑信息", definitive: true)
        }
        return parsed
    }

    public func chapters(albumId: String) async throws -> [TingyouChapter] {
        if let cached = cachedChapters(for: albumId) {
            return cached
        }
        let obj = try await requestJson(method: "GET", path: "chapters/\(albumId)")
        let rawList = (obj["chapters"] as? [[String: Any]]) ?? []
        let parsed = rawList.compactMap(Self.parseChapter).sorted { $0.index < $1.index }
        if !parsed.isEmpty {
            storeChapters(parsed, for: albumId)
        }
        return parsed
    }

    public func playUrl(albumId: String, chapterIndex: Int) async throws -> String {
        let obj = try await requestJson(
            method: "POST",
            path: "play",
            body: ["album_id": albumId, "chapter_idx": chapterIndex]
        )
        guard let rawUrl = obj["play_url"] as? String else {
            throw XmlyError("invalid_media", "听友源未返回有效播放地址")
        }
        return try XmlyIdentifiers.mediaUri(rawUrl)
    }

    public func rank(section: String = "hot", page: Int = 1) async throws -> [TingyouAlbum] {
        let obj = try await requestJson(
            method: "GET",
            path: "rank",
            query: ["section": section, "page": String(max(1, page))]
        )
        let rawList = (obj["items"] as? [[String: Any]]) ?? (obj["data"] as? [[String: Any]]) ?? []
        return rawList.compactMap(Self.parseAlbum)
    }

    // MARK: - Smart Resource Resolution for Ximalaya Tracks

    /// 根据喜马拉雅 `Track` 的专辑名、主播名、总集数、集号与分集标题，自动在听友听书源中精准识别并解析可播直链。
    public func resolve(track: Track, albumTotal: Int = 0) async throws -> ResolvedAudio {
        try await resolveDetailed(track: track, albumTotal: albumTotal).audio
    }

    public struct DetailedMatch {
        public let audio: ResolvedAudio
        public let album: TingyouAlbum
        public let chapter: TingyouChapter
        public let albumScore: Int
        public let chapterScore: Int
    }

    /// 带诊断详情的精准匹配与解析入口，便于回归测试与质量审计。
    public func resolveDetailed(track: Track, albumTotal: Int = 0) async throws -> DetailedMatch {
        try Task.checkCancellation()
        let rawAlbumTitle = track.album.isEmpty ? track.title : track.album
        let coreTitle = TingyouMatcher.extractCoreTitle(rawAlbumTitle)
        guard !coreTitle.isEmpty else {
            throw XmlyError("tingyou_no_match", "缺少专辑名称，无法匹配听友备用源", definitive: true)
        }

        let targetEpisode = TingyouMatcher.targetEpisodeNumber(for: track, albumCore: coreTitle)
        let cacheKey = track.albumKey.isEmpty ? "t:\(coreTitle)" : "\(track.albumKey)|\(coreTitle)"

        let rankedAlbums = try await matchedAlbums(
            cacheKey: cacheKey,
            coreTitle: coreTitle,
            rawAlbumTitle: rawAlbumTitle,
            artist: track.artist,
            albumTotal: albumTotal,
            targetEpisode: targetEpisode,
            allowCacheMiss: !track.album.isEmpty
        )

        guard !rankedAlbums.isEmpty else {
            throw XmlyError("tingyou_no_match", "听友备用源暂未收录《\(coreTitle)》", definitive: true)
        }

        // 先对前 4 张候选专辑做章节级质量评估：
        // 若第 1 张已达到高置信度（高分 + 时长吻合 + 非脏/重复专辑）则立即返回，否则择优对比其余候选再取直链
        struct EvaluatedCandidate {
            let album: TingyouAlbum
            let albumScore: Int
            let chapter: TingyouChapter
            let chapterScore: Int
            let combinedRank: Int
        }

        var evaluated: [EvaluatedCandidate] = []
        var lastErr: Error?

        for (idx, candidate) in rankedAlbums.prefix(4).enumerated() {
            try Task.checkCancellation()
            let aScore = TingyouMatcher.scoreAlbum(
                candidate: candidate,
                ximalayaTitle: rawAlbumTitle,
                ximalayaArtist: track.artist,
                expectedTotal: albumTotal,
                targetEpisode: targetEpisode
            )
            do {
                let list = try await chapters(albumId: candidate.id)
                guard !list.isEmpty else { continue }
                guard let matched = TingyouMatcher.matchChapter(chapters: list, track: track) else {
                    continue
                }
                let durHealthy = matched.chapter.duration > 0
                let durClose = (track.duration <= 30)
                    || (durHealthy && abs(matched.chapter.duration - track.duration) <= max(30, track.duration * 0.25))
                let dirtyTitle = TingyouMatcher.isDirtyChapterTitle(matched.chapter.title)

                var combined = matched.score * 2 + aScore
                if durHealthy { combined += 20 }
                if durClose && durHealthy { combined += 35 }
                if dirtyTitle { combined -= 160 }

                let item = EvaluatedCandidate(
                    album: candidate,
                    albumScore: aScore,
                    chapter: matched.chapter,
                    chapterScore: matched.score,
                    combinedRank: combined
                )
                evaluated.append(item)

                // 快路径：首选高置信度命中直接进入播放直链获取，不产生额外网络开销
                if idx == 0 && matched.score >= 155 && durHealthy && durClose && !dirtyTitle && aScore >= 135 {
                    break
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastErr = error
            }
        }

        let ordered = evaluated.sorted { a, b in
            if a.combinedRank != b.combinedRank { return a.combinedRank > b.combinedRank }
            return a.chapterScore > b.chapterScore
        }

        for item in ordered {
            try Task.checkCancellation()
            do {
                let url = try await playUrl(albumId: item.album.id, chapterIndex: item.chapter.index)
                let durationSec = item.chapter.duration > 0 ? item.chapter.duration : track.duration
                let enriched = (try? Track(
                    rawId: track.id,
                    title: track.title.isEmpty ? item.chapter.title : track.title,
                    artist: track.artist.isEmpty ? item.album.teller : track.artist,
                    artistUid: track.artistUid,
                    album: track.album.isEmpty ? item.album.title : track.album,
                    albumId: track.albumKey,
                    duration: durationSec,
                    orderNo: track.orderNo,
                    episode: track.episode ?? item.chapter.index,
                    officialPosition: track.officialPosition,
                    direction: track.direction,
                    audioExt: "m4a",
                    isPaid: track.isPaid,
                    isAuthorized: true,
                    coverUrl: track.coverUrl ?? item.album.coverUrl,
                    intro: track.intro
                )) ?? track
                let winningOrigin: String = lock.withLock { Self.origins[preferredOriginIndex] }
                let audio = ResolvedAudio(
                    url: url,
                    headers: Self.streamHeaders(origin: winningOrigin),
                    requiresReward: false,
                    track: enriched,
                    actualQuality: "tingyou_aac",
                    accountIdentity: XmlyClient.anonymous,
                    provider: .tingyou
                )
                return DetailedMatch(
                    audio: audio,
                    album: item.album,
                    chapter: item.chapter,
                    albumScore: item.albumScore,
                    chapterScore: item.chapterScore
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastErr = error
            }
        }

        throw lastErr ?? XmlyError("tingyou_no_episode", "听友备用源未找到匹配剧集", definitive: true)
    }

    private func matchedAlbums(
        cacheKey: String,
        coreTitle: String,
        rawAlbumTitle: String,
        artist: String,
        albumTotal: Int,
        targetEpisode: Int?,
        allowCacheMiss: Bool
    ) async throws -> [TingyouAlbum] {
        let now = Date()
        if let hit: CachedMatch = lock.withLock({ albumMatchCache[cacheKey] }) {
            if !hit.candidates.isEmpty {
                return TingyouMatcher.rankAlbums(
                    candidates: hit.candidates,
                    ximalayaTitle: rawAlbumTitle,
                    ximalayaArtist: artist,
                    expectedTotal: albumTotal,
                    targetEpisode: targetEpisode
                )
            }
            if allowCacheMiss && now.timeIntervalSince(hit.cachedAt) < Self.missCacheTtlSeconds {
                return []
            }
        }

        var pool: [TingyouAlbum] = []
        var seenIds: Set<String> = []
        func merge(_ incoming: [TingyouAlbum]) {
            for item in incoming where seenIds.insert(item.id).inserted {
                pool.append(item)
            }
        }

        func rankCurrent() -> [TingyouAlbum] {
            TingyouMatcher.rankAlbums(
                candidates: pool,
                ximalayaTitle: rawAlbumTitle,
                ximalayaArtist: artist,
                expectedTotal: albumTotal,
                targetEpisode: nil
            )
        }

        func topScore(_ list: [TingyouAlbum]) -> Int {
            guard let first = list.first else { return -100 }
            return TingyouMatcher.scoreAlbum(
                candidate: first,
                ximalayaTitle: rawAlbumTitle,
                ximalayaArtist: artist,
                expectedTotal: albumTotal,
                targetEpisode: nil
            )
        }

        func hasStrongNarratorMatch(_ list: [TingyouAlbum]) -> Bool {
            guard let first = list.first else { return false }
            let hints = TingyouMatcher.extractNarratorHints(artist: artist, albumTitle: rawAlbumTitle)
            guard !hints.isEmpty else { return topScore(list) >= 130 }
            let people = TingyouMatcher.normalize(first.teller + " " + first.author + " " + first.title)
            let matched = hints.contains { h in
                let nh = TingyouMatcher.normalize(h)
                return nh.count >= 2 && people.contains(nh)
            }
            return matched && topScore(list) >= 165
        }

        let page1 = try await search(keyword: coreTitle, page: 1)
        merge(page1)
        var episodeAgnostic = rankCurrent()

        // 听友搜索每页仅 10 条：热门书若第 1 页尚未命中同演播高分完整版，顺延翻查第 2~3 页
        if page1.count >= 10 && !hasStrongNarratorMatch(episodeAgnostic) {
            for nextPage in 2...3 {
                try Task.checkCancellation()
                guard let more = try? await search(keyword: coreTitle, page: nextPage), !more.isEmpty else {
                    break
                }
                merge(more)
                episodeAgnostic = rankCurrent()
                if hasStrongNarratorMatch(episodeAgnostic) || more.count < 10 {
                    break
                }
            }
        }

        // 若剥离卷次/版本前的主段更具体（如“鬼吹灯1合集”相对“鬼吹灯”），泛搜未命中高分演播时用原主段直搜一次
        if !hasStrongNarratorMatch(episodeAgnostic),
           let specific = TingyouMatcher.specificPrimaryQuery(rawAlbumTitle, coreTitle: coreTitle) {
            try Task.checkCancellation()
            if let bySpecific = try? await search(keyword: specific, page: 1), !bySpecific.isEmpty {
                merge(bySpecific)
                episodeAgnostic = rankCurrent()
            }
        }

        // 若目标书名被大量同人/派生书淹没（如“盗墓笔记”被“北派盗墓笔记”占满前 3 页）且存在明确演播线索，按演播名反查一次
        if !hasStrongNarratorMatch(episodeAgnostic) {
            let hints = TingyouMatcher.extractNarratorHints(artist: artist, albumTitle: rawAlbumTitle)
            if let pivot = TingyouMatcher.preferredNarratorPivot(hints: hints, coreTitle: coreTitle) {
                try Task.checkCancellation()
                if let byNarrator = try? await search(keyword: pivot, page: 1), !byNarrator.isEmpty {
                    merge(byNarrator)
                    episodeAgnostic = rankCurrent()
                }
            }
        }

        // 若核心词仍未命中且存在更短主书名，再做一次精准检索
        if episodeAgnostic.isEmpty {
            let shorter = TingyouMatcher.fallbackSearchKeyword(rawAlbumTitle, coreTitle: coreTitle)
            if let shorter, shorter != coreTitle {
                try Task.checkCancellation()
                if let extra = try? await search(keyword: shorter, page: 1), !extra.isEmpty {
                    merge(extra)
                    episodeAgnostic = rankCurrent()
                }
            }
        }

        let topToCache = Array(episodeAgnostic.prefix(8))
        if !topToCache.isEmpty || allowCacheMiss {
            lock.withLock {
                if albumMatchCache.count >= Self.maxAlbumCacheEntries {
                    if let oldestKey = albumMatchCache.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                        albumMatchCache.removeValue(forKey: oldestKey)
                    }
                }
                albumMatchCache[cacheKey] = CachedMatch(candidates: topToCache, cachedAt: now)
            }
        }
        return TingyouMatcher.rankAlbums(
            candidates: topToCache,
            ximalayaTitle: rawAlbumTitle,
            ximalayaArtist: artist,
            expectedTotal: albumTotal,
            targetEpisode: targetEpisode
        )
    }

    private func cachedChapters(for albumId: String) -> [TingyouChapter]? {
        lock.withLock {
            guard var entry = chaptersCache[albumId] else { return nil }
            entry.lastUsedAt = Date()
            chaptersCache[albumId] = entry
            return entry.chapters
        }
    }

    private func storeChapters(_ chapters: [TingyouChapter], for albumId: String) {
        lock.withLock {
            if chaptersCache.count >= Self.maxChapterAlbumsCached, chaptersCache[albumId] == nil {
                if let lruKey = chaptersCache.min(by: { $0.value.lastUsedAt < $1.value.lastUsedAt })?.key {
                    chaptersCache.removeValue(forKey: lruKey)
                }
            }
            chaptersCache[albumId] = CachedChapters(chapters: chapters, lastUsedAt: Date())
        }
    }

    // MARK: - JSON Parsing

    private static func parseAlbum(_ raw: [String: Any]) -> TingyouAlbum? {
        let idAny = raw["id"] ?? raw["album_id"]
        let idStr: String
        if let n = idAny as? NSNumber {
            idStr = String(n.int64Value)
        } else if let s = idAny as? String {
            idStr = s.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            return nil
        }
        guard !idStr.isEmpty, idStr.allSatisfy({ $0.isNumber }) else { return nil }

        let title = ((raw["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let coverRaw = ((raw["cover_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let coverUrl: String?
        if coverRaw.hasPrefix("https://") {
            coverUrl = coverRaw
        } else if coverRaw.hasPrefix("http://") {
            coverUrl = "https://" + coverRaw.dropFirst("http://".count)
        } else if coverRaw.hasPrefix("//") {
            coverUrl = "https:" + coverRaw
        } else {
            coverUrl = nil
        }

        let author = ((raw["author"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let teller = ((raw["teller"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cat = ((raw["cat"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let typeName = ((raw["type"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let count = (raw["count"] as? NSNumber)?.intValue ?? 0
        let status = (raw["status"] as? NSNumber)?.intValue ?? 0
        let intro = (raw["synopsis"] as? String)
            ?? (raw["description"] as? String)
            ?? (raw["intro"] as? String)
            ?? ""

        return TingyouAlbum(
            id: idStr,
            title: title,
            coverUrl: coverUrl,
            author: author,
            teller: teller,
            category: cat,
            typeName: typeName,
            count: max(0, count),
            status: status,
            intro: intro.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private static func parseChapter(_ raw: [String: Any]) -> TingyouChapter? {
        guard let index = (raw["index"] as? NSNumber)?.intValue, index > 0 else { return nil }
        let idStr: String
        if let n = raw["id"] as? NSNumber {
            idStr = String(n.int64Value)
        } else if let s = raw["id"] as? String, !s.isEmpty {
            idStr = s
        } else {
            idStr = String(index)
        }
        let title = ((raw["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = (raw["duration"] as? NSNumber)?.doubleValue ?? 0
        return TingyouChapter(
            id: idStr,
            index: index,
            title: title.isEmpty ? "第 \(index) 集" : title,
            duration: duration.isFinite ? max(0, duration) : 0
        )
    }
}

// MARK: - Intelligent Multi-Factor Resource Recognizer & Matcher

public enum TingyouMatcher {
    public static let minimumAlbumScore = 50
    public static let minimumChapterScore = 50

    private static let leadingBracketRegex = try! NSRegularExpression(pattern: #"^(?:【[^】]{1,28}】|\[[^\]]{1,28}\]|\([^)]{1,24}\)|（[^）]{1,24}）)\s*"#)
    private static let trailingBracketRegex = try! NSRegularExpression(pattern: #"\s*(?:【[^】]{1,40}】|\[[^\]]{1,40}\])$"#)
    private static let trailingParenRegex = try! NSRegularExpression(pattern: #"\s*(?:\([^)]{2,48}\)|（[^）]{2,48}）)$"#)
    private static let guillemetRegex = try! NSRegularExpression(pattern: #"《([^》]{2,36})》"#)
    private static let trailingEpisodeTailRegex = try! NSRegularExpression(pattern: #"[\s\-_—–:：]*(?:第\s*(?:\d+|[零〇一二两三四五六七八九十百千万]+)\s*[集话章回节讲期部]|精彩片花|片花|预告|序章|序言).*$"#)
    private static let trailingEditionSuffixRegex = try! NSRegularExpression(
        pattern: #"(?:[\s\-_—–·]*(?:第\s*\d+(?:\s*[-~至到]\s*\d+)?\s*[部季册卷集]|\d+\s*[-~至到]\s*\d+\s*[部季册回集]|\d+\s*合集|全景声|广播剧|有声小说|多人有声剧|有声剧|有声书|多人剧|多播版?|单播版?|全集|全篇|全本|合集|精装版|精制版|完整版|无删减版?|纯净版|高清版|超清版|3d音效|上部|下部|上册|下册|中册|上卷|下卷|上篇|下篇)|(?<=[\p{Han}\d])(?:上|下|中))$"#,
        options: .caseInsensitive
    )
    private static let episodePrefixRegex = try! NSRegularExpression(
        pattern: #"(?:第\s*(?:\d{1,6}|[零〇一二两三四五六七八九十百千万]{1,10})\s*[集话章回节讲期部]|(?:ep|episode|vol)\.?\s*\d{1,6}|^\s*0*\d{1,5}(?=[\s.\-_—–、:：\p{Han}]|$))"#,
        options: .caseInsensitive
    )
    private static let episodeChineseDigitsRegex = try! NSRegularExpression(pattern: #"第\s*(\d{1,6})\s*[集话章回节讲期部]"#)
    private static let episodeChineseWordsRegex = try! NSRegularExpression(pattern: #"第\s*([零〇一二两三四五六七八九十百千万]{1,10})\s*[集话章回节讲期部]"#)
    private static let episodeLatinRegex = try! NSRegularExpression(pattern: #"(?:ep|episode|vol)\.?\s*(\d{1,6})\b"#, options: .caseInsensitive)
    private static let volumeNumberRangeRegex = try! NSRegularExpression(pattern: #"\d+\s*[-~至到]\s*\d+\s*[部季册卷集回]|全\s*\d+\s*[部季册卷集回]"#)
    private static let volumeSingleNumberRegex = try! NSRegularExpression(pattern: #"(?:第\s*(\d{1,2})\s*[部季册卷]|(?<=[\p{Han}])(\d{1,2})(?=\s*(?:合集|部|季|册|卷|$)))"#)
    private static let volumePartRegex = try! NSRegularExpression(pattern: #"(?:(?<=》)|(?<=[\p{Han}\s]))(上部|下部|上册|下册|上卷|下卷|上篇|下篇|上|下)(?=$|[\s|丨｜/—–])"#)
    private static let episodeLeadingDigitsRegex = try! NSRegularExpression(pattern: #"^[\s\-_—–·.:：]*0*(\d{1,5})(?![年月日号岁元亿万季部天折%dD])"#)
    private static let episodeTrailingDigitsRegex = try! NSRegularExpression(pattern: #"(?:^|[\s\-_—–\p{Han}])0*(\d{1,4})$"#)

    private static let candidateOnlyPenalties: [(keyword: String, penalty: Int)] = [
        ("同款", 95),
        ("非完整", 70),
        ("此专辑重复", 120),
        ("伴奏", 70),
        ("广播体操", 80),
    ]
    private static let bidirectionalVariantPenalties: [(keyword: String, penalty: Int)] = [
        ("粤语", 80),
        ("方言", 75),
        ("闽南语", 75),
        ("四川话", 75),
        ("东北话", 75),
        ("解说", 80),
        ("解读", 80),
        ("解析", 75),
        ("精讲", 75),
        ("细节解密", 85),
        ("书评", 80),
        ("精简版", 70),
        ("速听", 75),
        ("美绘", 75),
        ("注音版", 75),
        ("广播剧", 35),
    ]
    private static let sequelMarkers = ["后传", "前传", "外传", "续集", "续传", "番外", "仙界篇", "第二部", "第三部", "第2部", "第3部"]
    private static let dirtyChapterMarkers = ["此专辑重复", "请搜索章节多", "请搜章节多", "专辑已停更", "音频已失效"]
    private static let trailerMarkers = ["预告", "片花", "序言", "序章", "楔子", "搜新书", "推荐语", "主题曲", "片尾曲", "送祝福", "活动页", "福利"]
    private static let promoParenMarkers = ["订阅", "好评", "搜", "新书", "月票", "点赞", "转发", "评论", "抖音", "加更", "听书", "红包", "打call", "满星", "欢迎收听", "原著", "同名动漫", "新版", "动画", "活动", "点击", "置顶", "赢月卡", "了解更多"]
    private static let noiseSegments = ["免费", "爆更", "爆更版", "vip", "有声小说", "多人有声剧", "精品多人剧", "有声剧", "广播剧", "多人剧", "精品", "完结", "全集", "无删减", "正版", "经典", "多人", "双播", "单播", "高清", "超清", "精装", "精制", "tme有声剧场", "喜马拉雅", "一路听天下", "中广影音"]

    public static func isDirtyChapterTitle(_ title: String) -> Bool {
        dirtyChapterMarkers.contains { title.contains($0) }
    }

    private static func firstSegmentBeforePipes(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<3 {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let stripped = leadingBracketRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            if stripped == text || stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break }
            text = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let seps = CharacterSet(charactersIn: "|丨｜/—–")
        let parts = text
            .components(separatedBy: seps)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.first ?? text
    }

    public static func extractCoreTitle(_ raw: String) -> String {
        let firstSeg = firstSegmentBeforePipes(raw)
        guard !firstSeg.isEmpty else { return "" }

        var primary = firstSeg

        // 1. 若主段中存在明确的中文书名号《...》（如《剑来》上、《诛仙》全篇、传统侠义评书《白眉大侠》），优先提取书名号内权威书名
        let segRange = NSRange(primary.startIndex..<primary.endIndex, in: primary)
        if let m = guillemetRegex.firstMatch(in: primary, range: segRange),
           let cap = Range(m.range(at: 1), in: primary) {
            let inside = String(primary[cap]).trimmingCharacters(in: .whitespacesAndNewlines)
            if inside.count >= 2 {
                primary = inside
            }
        } else {
            primary = primary
                .replacingOccurrences(of: "《", with: "")
                .replacingOccurrences(of: "》", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 2. 剥离主段前导“主播/评书：书名”前缀（如 "单田芳评书：白眉大侠" / "袁阔成：三国演义"）
        if let colonIdx = primary.firstIndex(where: { $0 == "：" || $0 == ":" }) {
            let lhs = String(primary[..<colonIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rhs = String(primary[primary.index(after: colonIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if rhs.count >= 2 && (lhs.hasSuffix("评书") || lhs.hasSuffix("演播") || lhs.hasSuffix("播讲") || (lhs.count >= 2 && lhs.count <= 4 && !lhs.contains("第"))) {
                // 仅当右侧看似独立书名（而非副标题“无限：从超忆症...”）时剥离前导主播名
                let looksLikeAuthorColon = lhs.hasSuffix("评书") || lhs.hasSuffix("演播") || lhs.hasSuffix("播讲")
                    || (rhs.count <= 10 && !rhs.hasPrefix("从"))
                if looksLikeAuthorColon {
                    primary = rhs
                }
            }
        }

        // 3. 剥离尾部装饰方括号与分集尾巴（防御传入单集标题如 "灵境行者-第001集 礼物【超好听】"）
        for regex in [trailingBracketRegex, trailingEpisodeTailRegex] {
            let range = NSRange(primary.startIndex..<primary.endIndex, in: primary)
            let trimmed = regex.stringByReplacingMatches(in: primary, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 2 { primary = trimmed }
        }

        // 4. 去除主标题尾部括号附加说明，如 "灵境行者（多人剧）" / "超级惊悚直播（3D音效" -> "灵境行者" / "超级惊悚直播"
        if let openIdx = primary.firstIndex(where: { $0 == "(" || $0 == "（" }),
           openIdx > primary.startIndex {
            let before = String(primary[..<openIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if before.count >= 2 { primary = before }
        }

        // 5. 剥离尾部卷次/版本/形态后缀（如 "斗破苍穹 全景声" / "盗墓笔记第1-8部" / "鬼吹灯1合集" / "剑来上"）
        for _ in 0..<2 {
            let range = NSRange(primary.startIndex..<primary.endIndex, in: primary)
            let stripped = trailingEditionSuffixRegex.stringByReplacingMatches(in: primary, range: range, withTemplate: "")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-—–_·")))
            if stripped == primary || stripped.count < 2 { break }
            primary = stripped
        }

        return primary
    }

    public static func specificPrimaryQuery(_ raw: String, coreTitle: String) -> String? {
        let seg = firstSegmentBeforePipes(raw)
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !seg.isEmpty, seg != coreTitle, seg.count >= 2, seg.count <= 14 else { return nil }
        guard !seg.contains("第") || seg.contains("部") || seg.contains("季") || seg.contains("合集") else { return nil }
        return seg
    }

    public static func fallbackSearchKeyword(_ raw: String, coreTitle: String) -> String? {
        let splitters = CharacterSet(charactersIn: " :：-—–_（(【[")
        if let range = coreTitle.rangeOfCharacter(from: splitters) {
            let first = String(coreTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if first.count >= 2 && first != coreTitle { return first }
        }
        if coreTitle.count > 10 {
            return String(coreTitle.prefix(8))
        }
        return nil
    }

    public static func normalize(_ raw: String) -> String {
        let folded = raw.precomposedStringWithCompatibilityMapping.lowercased()
        let allowed = folded.unicodeScalars.filter { scalar in
            CharacterSet.alphanumerics.contains(scalar) || (scalar.value >= 0x4E00 && scalar.value <= 0x9FFF)
        }
        return String(String.UnicodeScalarView(allowed))
    }

    public static func extractNarratorHints(artist: String, albumTitle: String) -> [String] {
        var tokens: [String] = []
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanArtist.count >= 2 && !noiseSegments.contains(cleanArtist.lowercased()) {
            tokens.append(cleanArtist)
            for prefix in ["有声的", "主播", "播音", "有声", "CV", "cv"] {
                if cleanArtist.hasPrefix(prefix) {
                    let stem = String(cleanArtist.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if stem.count >= 2 && !noiseSegments.contains(stem.lowercased()) { tokens.append(stem) }
                }
            }
            for suffix in ["讲故事", "工作室", "评书", "演播", "有声", "官方", "出品", "播讲", "本尊", "_"] {
                if cleanArtist.hasSuffix(suffix) {
                    let stem = String(cleanArtist.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if stem.count >= 2 && !noiseSegments.contains(stem.lowercased()) { tokens.append(stem) }
                }
            }
        }
        let seps = CharacterSet(charactersIn: "|丨｜/—–&· ，,（()）")
        for seg in albumTitle.components(separatedBy: seps) {
            let s = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            for marker in ["经典版", "精制版", "精装版", "领衔演播", "讲故事多人版", "讲故事", "演播", "出品", "播讲", "评书", "配音多播版本", "配音", "单播", "双播", "团队", "监制", "工作室", "版"] {
                if s.hasSuffix(marker) && s.count > marker.count + 1 {
                    let stem = String(s.dropLast(marker.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if stem.count >= 2 && stem.count <= 8 && !noiseSegments.contains(stem.lowercased()) {
                        tokens.append(stem)
                    }
                }
            }
            if let leadRange = s.range(of: "领衔"), leadRange.lowerBound > s.startIndex {
                let stem = String(s[..<leadRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if stem.count >= 2 && stem.count <= 8 && !noiseSegments.contains(stem.lowercased()) {
                    tokens.append(stem)
                }
            }
        }
        var seen: Set<String> = []
        return tokens.filter { t in
            let n = normalize(t)
            guard n.count >= 2, !noiseSegments.contains(n) else { return false }
            return seen.insert(n).inserted
        }
    }

    /// 选取最适合在听友源按演播反查的简短姓名（例如 "周建龙"、"单田芳"、"光合积木"）。
    public static func preferredNarratorPivot(hints: [String], coreTitle: String) -> String? {
        let normCore = normalize(coreTitle)
        // 优先选 2~5 字的精炼演播名（如 "周建龙" / "单田芳" / "头陀渊" / "大斌" / "光合积木"），避开与书名相同的词
        let candidates = hints.filter { h in
            let nh = normalize(h)
            return nh.count >= 2 && nh.count <= 8 && nh != normCore && !noiseSegments.contains(nh)
        }
        return candidates.min(by: { $0.count < $1.count })
    }

    private static func extraTitleSegments(_ raw: String) -> [String] {
        let seps = CharacterSet(charactersIn: "|丨｜/—–")
        let parts = raw.components(separatedBy: seps)
            .dropFirst()
            .map { normalize($0) }
            .filter { $0.count >= 3 && !noiseSegments.contains($0) }
        return parts
    }

    /// 提取专辑主标题中的显式单卷/单部标识（如 "鬼吹灯1合集" -> "1"、"鬼吹灯2合集" -> "2"、"《剑来》上" -> "上"），
    /// 自动忽略全集范围（如 "1-8部" / "全3季"）。仅当双方都标注且互相冲突时拦截跨部误配。
    public static func extractSeriesVolumeTag(_ raw: String) -> String? {
        let seg = firstSegmentBeforePipes(raw)
        guard !seg.isEmpty else { return nil }
        let range = NSRange(seg.startIndex..<seg.endIndex, in: seg)
        if volumeNumberRangeRegex.firstMatch(in: seg, range: range) != nil {
            return nil
        }
        if let m = volumeSingleNumberRegex.firstMatch(in: seg, range: range) {
            for group in [1, 2] {
                if m.range(at: group).location != NSNotFound,
                   let cap = Range(m.range(at: group), in: seg) {
                    return String(seg[cap])
                }
            }
        }
        if let m = volumePartRegex.firstMatch(in: seg, range: range),
           let cap = Range(m.range(at: 1), in: seg) {
            let part = String(seg[cap])
            if part.hasPrefix("上") { return "上" }
            if part.hasPrefix("下") { return "下" }
        }
        return nil
    }

    public static func scoreAlbum(
        candidate: TingyouAlbum,
        ximalayaTitle: String,
        ximalayaArtist: String,
        expectedTotal: Int = 0,
        targetEpisode: Int? = nil
    ) -> Int {
        let srcCore = normalize(extractCoreTitle(ximalayaTitle))
        let candCore = normalize(extractCoreTitle(candidate.title))
        let candFull = normalize(candidate.title)
        guard !srcCore.isEmpty, !candCore.isEmpty else { return -100 }

        let srcFirstSeg = firstSegmentBeforePipes(ximalayaTitle)
        let candFirstSeg = firstSegmentBeforePipes(candidate.title)

        var score = 0
        if candCore == srcCore {
            score += 100
        } else if candCore.hasPrefix(srcCore) || srcCore.hasPrefix(candCore) {
            let shorter = min(srcCore.count, candCore.count)
            let longer = max(srcCore.count, candCore.count)
            score += (Double(shorter) / Double(max(1, longer)) >= 0.6) ? 78 : 55
        } else if candCore.contains(srcCore) {
            score += 52
        } else if candFull.contains(srcCore) {
            // 出现在分隔符后段很可能是“xxx|大奉打更人同款”引流标题
            score += 10
        } else {
            return -100
        }

        // 1. 续作 / 派生书强拦截（如“白眉大侠”严禁误配“白眉大侠后传”，“凡人修仙传”严禁误配“凡人修仙传之仙界篇”，“剑来”严禁误配“剑来之镖师冷妃”）
        if candCore != srcCore {
            let remainder = candCore.hasPrefix(srcCore)
                ? String(candCore.dropFirst(srcCore.count))
                : (srcCore.hasPrefix(candCore) ? String(srcCore.dropFirst(candCore.count)) : "")
            if remainder.hasPrefix("之") && remainder.count >= 2 {
                score -= 110
            }
        }
        for marker in sequelMarkers {
            let srcHas = srcFirstSeg.contains(marker)
            let candHas = candFirstSeg.contains(marker)
            if srcHas != candHas {
                score -= 110
            }
        }
        // 1b. 同系列不同分卷/分部强隔离（如“鬼吹灯1合集”严禁匹配“鬼吹灯2合集”，“上部”严禁匹配“下部”）
        if let srcVol = extractSeriesVolumeTag(ximalayaTitle),
           let candVol = extractSeriesVolumeTag(candidate.title) {
            if srcVol != candVol {
                score -= 120
            } else {
                score += 20
            }
        }

        // 2. 引流 / 残缺 / 脏专辑惩罚（候选单向）与方言 / 解读 / 广播剧双向题材隔离
        let srcLower = ximalayaTitle.lowercased()
        let candLower = (candidate.title + " " + candidate.teller).lowercased()
        for item in candidateOnlyPenalties {
            if candLower.contains(item.keyword) && !srcLower.contains(item.keyword) {
                score -= item.penalty
            }
        }
        for item in bidirectionalVariantPenalties {
            let srcHas = srcLower.contains(item.keyword)
            let candHas = candLower.contains(item.keyword)
            if srcHas != candHas {
                score -= item.penalty
            }
        }

        // 3. 演播 / 主播 / 原著作者分级加分（精确匹配 > 词干匹配）
        let normArtist = normalize(ximalayaArtist)
        let normTeller = normalize(candidate.teller)
        let candPeople = normalize(candidate.teller + " " + candidate.author + " " + candidate.title)
        if normArtist.count >= 2 && !noiseSegments.contains(normArtist) && (normTeller == normArtist || normTeller.contains(normArtist)) {
            score += 60
        } else {
            let hints = extractNarratorHints(artist: ximalayaArtist, albumTitle: ximalayaTitle)
            for h in hints {
                let nh = normalize(h)
                if nh.count >= 2 && candPeople.contains(nh) {
                    score += 45
                    break
                }
            }
        }

        // 4. 全标题附加分段重合度加分（精准锁定同源镜像专辑，打破“裸书名”与“完整原版标题”平局）
        let srcExtras = extraTitleSegments(ximalayaTitle)
        if !srcExtras.isEmpty {
            var overlapBonus = 0
            for seg in srcExtras {
                if candFull.contains(seg) {
                    overlapBonus += 10
                    if overlapBonus >= 30 { break }
                }
            }
            score += overlapBonus
        }

        // 5. 集数一致性与目标集可达性评分
        if candidate.count > 0 {
            if let ep = targetEpisode, ep > candidate.count + 5 {
                score -= 65
            } else if expectedTotal > 0 {
                if expectedTotal <= 10 && candidate.count >= 100 {
                    // 防止 2~10 集的宣传/片花/预告专辑误配成上千集正片专辑
                    score -= 55
                } else {
                    let absDiff = abs(candidate.count - expectedTotal)
                    let diffRatio = Double(absDiff) / Double(max(1, expectedTotal))
                    if absDiff <= 1 {
                        score += 35
                    } else if diffRatio <= 0.05 {
                        score += 28
                    } else if diffRatio <= 0.15 {
                        score += 16
                    } else if diffRatio <= 0.30 {
                        score += 6
                    } else if diffRatio > 0.55 {
                        score -= 20
                    }
                }
            }
        }

        return score
    }

    public static func rankAlbums(
        candidates: [TingyouAlbum],
        ximalayaTitle: String,
        ximalayaArtist: String,
        expectedTotal: Int = 0,
        targetEpisode: Int? = nil
    ) -> [TingyouAlbum] {
        candidates
            .map { album in
                (album, scoreAlbum(
                    candidate: album,
                    ximalayaTitle: ximalayaTitle,
                    ximalayaArtist: ximalayaArtist,
                    expectedTotal: expectedTotal,
                    targetEpisode: targetEpisode
                ))
            }
            .filter { $0.1 >= minimumAlbumScore }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                if expectedTotal > 0 {
                    let da = abs(a.0.count - expectedTotal)
                    let db = abs(b.0.count - expectedTotal)
                    if da != db { return da < db }
                }
                return a.0.count > b.0.count
            }
            .map { $0.0 }
    }

    /// 解析中文数字（如 `二`、`四十六`、`一百一十八`、`两千零七`）为正整数。
    public static func parseChineseNumber(_ raw: String) -> Int? {
        let digits: [Character: Int] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3,
            "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000, "万": 10000]
        var total = 0
        var section = 0
        var current = 0
        var hasValid = false

        for ch in raw {
            if let d = digits[ch] {
                current = d
                hasValid = true
            } else if let u = units[ch] {
                hasValid = true
                if u == 10000 {
                    section = (section + current) * u
                    total += section
                    section = 0
                    current = 0
                } else {
                    let factor = (current == 0 && u == 10 && section == 0 && total == 0) ? 1 : max(1, current)
                    section += factor * u
                    current = 0
                }
            } else {
                return nil
            }
        }
        guard hasValid else { return nil }
        let result = total + section + current
        return result > 0 ? result : nil
    }

    public static func extractEpisodeNumber(from title: String, albumCore: String = "") -> Int? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

        // 1. 阿拉伯数字 "第001集 / 第46章 / 第12回"
        if let m = episodeChineseDigitsRegex.firstMatch(in: trimmed, range: fullRange),
           let cap = Range(m.range(at: 1), in: trimmed),
           let num = Int(trimmed[cap]), num > 0 {
            return num
        }
        // 2. 中文数字 "第二章 / 第四十六章 / 之一百一十八"
        if let m = episodeChineseWordsRegex.firstMatch(in: trimmed, range: fullRange),
           let cap = Range(m.range(at: 1), in: trimmed),
           let num = parseChineseNumber(String(trimmed[cap])), num > 0 {
            return num
        }
        // 3. 英文编号 "EP48 / Vol.12"
        if let m = episodeLatinRegex.firstMatch(in: trimmed, range: fullRange),
           let cap = Range(m.range(at: 1), in: trimmed),
           let num = Int(trimmed[cap]), num > 0 {
            return num
        }
        // 4. 剥离书名与前导括号/版本标签后，提取如 "灵境行者（粤语版）0048-婴灵（1）"、"庆余年0040初入范府"、"剑来001❤" 中的前置集号
        var work = trimmed
        for _ in 0..<2 {
            let r = NSRange(work.startIndex..<work.endIndex, in: work)
            let stripped = leadingBracketRegex.stringByReplacingMatches(in: work, range: r, withTemplate: "")
            if stripped == work { break }
            work = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !albumCore.isEmpty {
            let foldedCore = albumCore.precomposedStringWithCompatibilityMapping.lowercased()
            let foldedWork = work.precomposedStringWithCompatibilityMapping.lowercased()
            if foldedWork.hasPrefix(foldedCore) {
                work = String(foldedWork.dropFirst(foldedCore.count))
            } else if foldedWork.hasPrefix("《\(foldedCore)》") {
                work = String(foldedWork.dropFirst(foldedCore.count + 2))
            }
        }
        for _ in 0..<3 {
            let r = NSRange(work.startIndex..<work.endIndex, in: work)
            let stripped = leadingBracketRegex.stringByReplacingMatches(in: work, range: r, withTemplate: "")
            if stripped == work { break }
            work = stripped
        }
        let workRange = NSRange(work.startIndex..<work.endIndex, in: work)
        if let m = episodeLeadingDigitsRegex.firstMatch(in: work, range: workRange),
           let cap = Range(m.range(at: 1), in: work),
           let num = Int(work[cap]), num > 0, !(num >= 1980 && num <= 2035) {
            return num
        }
        // 5. 剥离尾部推广括号后，提取如 "雪中悍刀行之西北有雏凤 46" / "单田芳评书三国演义002" / "笼中雀045" 末尾集号
        let cleanedTail = stripPromoBrackets(work)
        let tailRange = NSRange(cleanedTail.startIndex..<cleanedTail.endIndex, in: cleanedTail)
        if let m = episodeTrailingDigitsRegex.firstMatch(in: cleanedTail, range: tailRange),
           let cap = Range(m.range(at: 1), in: cleanedTail),
           let num = Int(cleanedTail[cap]), num > 0, !(num >= 1980 && num <= 2035) {
            return num
        }
        return nil
    }

    public static func targetEpisodeNumber(for track: Track, albumCore: String = "") -> Int? {
        if let ep = track.episode, ep > 0 { return ep }
        let core = albumCore.isEmpty ? extractCoreTitle(track.album) : albumCore
        if let hint = extractEpisodeNumber(from: track.title, albumCore: core), hint > 0 { return hint }
        if let pos = track.officialPosition, pos > 0 { return pos }
        if let ord = track.orderNo, ord > 0 { return ord }
        return nil
    }

    private static func stripPromoBrackets(_ raw: String) -> String {
        var work = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<2 {
            var changed = false
            for regex in [leadingBracketRegex, trailingBracketRegex] {
                let r = NSRange(work.startIndex..<work.endIndex, in: work)
                let stripped = regex.stringByReplacingMatches(in: work, range: r, withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if stripped != work && !stripped.isEmpty {
                    work = stripped
                    changed = true
                }
            }
            // 仅当尾部圆括号明显为推广文案（长度 >= 6 或含推广关键词）时剥离，保留（1）/（2）/（上）/（下）等分节号
            let rParen = NSRange(work.startIndex..<work.endIndex, in: work)
            if let m = trailingParenRegex.firstMatch(in: work, range: rParen),
               let fullRange = Range(m.range, in: work) {
                let tailText = String(work[fullRange])
                let lower = tailText.lowercased()
                let isPromo = tailText.count >= 8 || promoParenMarkers.contains { lower.contains($0) }
                if isPromo {
                    let stripped = String(work[..<fullRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty {
                        work = stripped
                        changed = true
                    }
                }
            }
            if !changed { break }
        }
        return work
    }

    public static func extractChapterSubtitle(_ title: String, albumCore: String) -> String {
        var work = stripPromoBrackets(title)
        if !albumCore.isEmpty {
            let foldedCore = albumCore.precomposedStringWithCompatibilityMapping.lowercased()
            let foldedWork = work.precomposedStringWithCompatibilityMapping.lowercased()
            if foldedWork.hasPrefix(foldedCore) {
                work = String(foldedWork.dropFirst(foldedCore.count))
            } else {
                work = foldedWork
                    .replacingOccurrences(of: "《\(foldedCore)》", with: "")
                    .replacingOccurrences(of: foldedCore, with: "")
            }
        }
        work = work.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-—–_·:：")))
        // 再剥离紧跟书名后的版本标签如 （粤语版）
        let leadRange = NSRange(work.startIndex..<work.endIndex, in: work)
        let afterLead = leadingBracketRegex.stringByReplacingMatches(in: work, range: leadRange, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !afterLead.isEmpty { work = afterLead }
        let range = NSRange(work.startIndex..<work.endIndex, in: work)
        work = episodePrefixRegex.stringByReplacingMatches(in: work, range: range, withTemplate: " ")
        return normalize(work)
    }

    private static func isTrailerOrPromoTrack(_ title: String, explicitEpisode: Int?) -> Bool {
        guard explicitEpisode == nil else { return false }
        return trailerMarkers.contains { title.contains($0) }
    }

    public static func matchChapter(
        chapters: [TingyouChapter],
        track: Track
    ) -> (chapter: TingyouChapter, score: Int)? {
        guard !chapters.isEmpty else { return nil }
        let albumCore = extractCoreTitle(track.album.isEmpty ? track.title : track.album)
        let explicitTrackEp = (track.episode != nil && track.episode! > 0)
            ? track.episode
            : extractEpisodeNumber(from: track.title, albumCore: albumCore)
        let targetEp = explicitTrackEp ?? targetEpisodeNumber(for: track, albumCore: albumCore)
        let targetSub = extractChapterSubtitle(track.title, albumCore: albumCore)
        let trackIsTrailer = isTrailerOrPromoTrack(track.title, explicitEpisode: explicitTrackEp)

        var best: (chapter: TingyouChapter, score: Int)?

        for ch in chapters {
            var score = 0
            let chEpHint = extractEpisodeNumber(from: ch.title, albumCore: albumCore)
            let epMatchesHint = (targetEp != nil && chEpHint == targetEp)
            let epMatchesIndex = (targetEp != nil && ch.index == targetEp)

            if isDirtyChapterTitle(ch.title) {
                score -= 80
            }

            if epMatchesHint {
                // 宣传/预告/片花曲目（无显式集号）不得仅凭位置号命中正片第 N 集
                score += trackIsTrailer ? 10 : 85
            } else if epMatchesIndex {
                score += trackIsTrailer ? 10 : 60
            } else if let targetEp, abs(ch.index - targetEp) <= 10 {
                // 允许片花/序章造成 ±10 集序号偏移，留给副标题精确匹配命中
                score += 12
            }

            let chSub = extractChapterSubtitle(ch.title, albumCore: albumCore)
            var subtitleMatched = false
            var subtitleContradicted = false
            var subtitleOverlapRatio = 1.0
            if targetSub.count >= 2 && chSub.count >= 2 {
                if targetSub == chSub {
                    score += (epMatchesHint || epMatchesIndex) ? 65 : 115
                    subtitleMatched = true
                } else if targetSub.count >= 3 && chSub.count >= 3 && (chSub.contains(targetSub) || targetSub.contains(chSub)) {
                    score += 80
                    subtitleMatched = true
                } else if targetSub.count >= 3 && chSub.count >= 3 {
                    let s1 = Set(targetSub)
                    let s2 = Set(chSub)
                    let sharedCount = s1.intersection(s2).count
                    subtitleOverlapRatio = Double(sharedCount) / Double(max(1, min(s1.count, s2.count)))
                    if sharedCount == 0 {
                        subtitleContradicted = true
                        if !epMatchesHint {
                            score -= 35
                        } else if targetSub.count >= 4 && chSub.count >= 4 {
                            score -= 45
                        }
                    } else if subtitleOverlapRatio >= 0.65 {
                        score += 55
                        subtitleMatched = true
                    }
                }
            }

            // 宣传/预告曲目必须副标题真实吻合才允许命中，防止“预告/搜新书”误播正片第 2 集
            if trackIsTrailer && !subtitleMatched {
                continue
            }

            // 如果既没匹配集号又没匹配副标题，跳过避免误选无关章节
            if !subtitleMatched && !epMatchesHint && !epMatchesIndex {
                continue
            }
            if subtitleContradicted && !epMatchesHint && score < minimumChapterScore {
                continue
            }

            if track.duration > 30 && ch.duration > 0 {
                let diff = abs(ch.duration - track.duration)
                if diff <= 15 {
                    score += 25
                } else if diff <= 45 {
                    score += 12
                } else if !subtitleMatched && diff > max(90, track.duration * 0.50) {
                    // 跨版本错集防护：副标题明显矛盾且时长相差 > 50% (>90s) 时大幅降分拦截
                    if subtitleContradicted || subtitleOverlapRatio < 0.20 {
                        score -= 65
                    } else {
                        score -= 20
                    }
                }
            }

            if score >= minimumChapterScore {
                if best == nil || score > best!.score {
                    best = (ch, score)
                }
            }
        }
        return best
    }
}
