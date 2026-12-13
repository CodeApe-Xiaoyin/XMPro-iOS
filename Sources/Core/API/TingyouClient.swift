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
    private static let maxAlbumCacheEntries = 32
    private static let maxChapterAlbumsCached = 4
    private static let missCacheTtlSeconds: TimeInterval = 15 * 60

    private let baseUrl: String
    private let sessionId: String
    private let lock = NSLock()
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
            return prev
        }
        old.invalidateAndCancel()
    }

    public func purgeCaches(keepingAlbumKey: String? = nil) {
        lock.withLock {
            if let keepingAlbumKey, let kept = albumMatchCache[keepingAlbumKey] {
                let keepIds = Set(kept.candidates.map { $0.id })
                albumMatchCache = [keepingAlbumKey: kept]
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
        var h: [String: String] = [
            "Accept": "application/json",
            "User-Agent": XmlyUserAgent.mobileWeb,
            "x-listening-session": sessionId,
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
                guard data.count <= XmlyHttp.maxResponseBytes else {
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
        try Task.checkCancellation()
        let rawAlbumTitle = track.album.isEmpty ? track.title : track.album
        let coreTitle = TingyouMatcher.extractCoreTitle(rawAlbumTitle)
        guard !coreTitle.isEmpty else {
            throw XmlyError("tingyou_no_match", "缺少专辑名称，无法匹配听友备用源", definitive: true)
        }

        let targetEpisode = TingyouMatcher.targetEpisodeNumber(for: track)
        let cacheKey = track.albumKey.isEmpty ? coreTitle : track.albumKey

        let rankedAlbums = try await matchedAlbums(
            cacheKey: cacheKey,
            coreTitle: coreTitle,
            rawAlbumTitle: rawAlbumTitle,
            artist: track.artist,
            albumTotal: albumTotal,
            targetEpisode: targetEpisode
        )

        guard !rankedAlbums.isEmpty else {
            throw XmlyError("tingyou_no_match", "听友备用源暂未收录《\(coreTitle)》", definitive: true)
        }

        // 依次尝试评分最高的前 2 张候选专辑，防止第一张版本集数不全或标题不匹配
        var lastErr: Error?
        for candidate in rankedAlbums.prefix(2) {
            try Task.checkCancellation()
            do {
                let list = try await chapters(albumId: candidate.id)
                guard !list.isEmpty else { continue }
                guard let matched = TingyouMatcher.matchChapter(chapters: list, track: track) else {
                    continue
                }
                let url = try await playUrl(albumId: candidate.id, chapterIndex: matched.chapter.index)
                let durationSec = matched.chapter.duration > 0 ? matched.chapter.duration : track.duration
                let enriched = (try? Track(
                    rawId: track.id,
                    title: track.title.isEmpty ? matched.chapter.title : track.title,
                    artist: track.artist.isEmpty ? candidate.teller : track.artist,
                    artistUid: track.artistUid,
                    album: track.album.isEmpty ? candidate.title : track.album,
                    albumId: track.albumKey,
                    duration: durationSec,
                    orderNo: track.orderNo,
                    episode: track.episode ?? matched.chapter.index,
                    officialPosition: track.officialPosition,
                    direction: track.direction,
                    audioExt: "m4a",
                    isPaid: track.isPaid,
                    isAuthorized: true,
                    coverUrl: track.coverUrl ?? candidate.coverUrl,
                    intro: track.intro
                )) ?? track
                let winningOrigin: String = lock.withLock { Self.origins[preferredOriginIndex] }
                return ResolvedAudio(
                    url: url,
                    headers: Self.streamHeaders(origin: winningOrigin),
                    requiresReward: false,
                    track: enriched,
                    actualQuality: "tingyou_aac",
                    accountIdentity: XmlyClient.anonymous,
                    provider: .tingyou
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
        targetEpisode: Int?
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
            if now.timeIntervalSince(hit.cachedAt) < Self.missCacheTtlSeconds {
                return []
            }
        }

        var pool: [TingyouAlbum] = try await search(keyword: coreTitle, page: 1)
        // 缓存与具体集号无关的候选集合，避免高集号超出收录范围时把整张专辑错误标记为未命中
        var episodeAgnostic = TingyouMatcher.rankAlbums(
            candidates: pool,
            ximalayaTitle: rawAlbumTitle,
            ximalayaArtist: artist,
            expectedTotal: albumTotal,
            targetEpisode: nil
        )

        // 若核心词命中率低且存在更短标题，再做一次精准检索
        if episodeAgnostic.isEmpty {
            let shorter = TingyouMatcher.fallbackSearchKeyword(rawAlbumTitle, coreTitle: coreTitle)
            if let shorter, shorter != coreTitle {
                let extra = (try? await search(keyword: shorter, page: 1)) ?? []
                if !extra.isEmpty {
                    let existing = Set(pool.map { $0.id })
                    pool.append(contentsOf: extra.filter { !existing.contains($0.id) })
                    episodeAgnostic = TingyouMatcher.rankAlbums(
                        candidates: pool,
                        ximalayaTitle: rawAlbumTitle,
                        ximalayaArtist: artist,
                        expectedTotal: albumTotal,
                        targetEpisode: nil
                    )
                }
            }
        }

        let topToCache = Array(episodeAgnostic.prefix(6))
        lock.withLock {
            if albumMatchCache.count >= Self.maxAlbumCacheEntries {
                if let oldestKey = albumMatchCache.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                    albumMatchCache.removeValue(forKey: oldestKey)
                }
            }
            albumMatchCache[cacheKey] = CachedMatch(candidates: topToCache, cachedAt: now)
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

    private static let leadingBracketRegex = try! NSRegularExpression(pattern: #"^(?:【[^】]{1,18}】|\[[^\]]{1,18}\]|\([^)]{1,18}\)|（[^）]{1,18}）)\s*"#)
    private static let episodePrefixRegex = try! NSRegularExpression(pattern: #"(?:第\s*\d+\s*[集话章回节讲期部]|(?:ep|episode|vol)\.?\s*\d+|^\s*\d{1,5}\s*[.\-、:：\s]+)"#, options: .caseInsensitive)
    private static let variantKeywords = ["同款", "粤语", "方言", "闽南语", "四川话", "东北话", "解说", "精简版", "非完整", "速听", "广播体操", "伴奏"]
    private static let noiseSegments = ["免费", "爆更", "爆更版", "vip", "有声小说", "多人有声剧", "精品多人剧", "有声剧", "广播剧", "多人剧", "精品", "完结", "全集", "无删减", "正版"]

    public static func extractCoreTitle(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // 剥离前导装饰标签如 【爆更】 / 【免费】 / 【非完整版】
        for _ in 0..<3 {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let stripped = leadingBracketRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
            if stripped == text || stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break }
            text = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 按常见专辑标题分隔符提取主书名
        let seps = CharacterSet(charactersIn: "|丨｜/—–")
        let parts = text
            .components(separatedBy: seps)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var primary = parts.first ?? text
        primary = primary
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 去除主标题尾部括号附加说明，如 "灵境行者（多人剧）" -> "灵境行者"
        if let openIdx = primary.firstIndex(where: { $0 == "(" || $0 == "（" }),
           openIdx > primary.startIndex {
            let before = String(primary[..<openIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if before.count >= 2 { primary = before }
        }
        return primary
    }

    public static func fallbackSearchKeyword(_ raw: String, coreTitle: String) -> String? {
        if let spaceIdx = coreTitle.firstIndex(of: " ") {
            let first = String(coreTitle[..<spaceIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if first.count >= 2 && first != coreTitle { return first }
        }
        if let colonIdx = coreTitle.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            let first = String(coreTitle[..<colonIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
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
        if cleanArtist.count >= 2 {
            tokens.append(cleanArtist)
            for suffix in ["讲故事", "工作室", "演播", "有声", "官方", "出品", "播讲", "_"] {
                if cleanArtist.hasSuffix(suffix) {
                    let stem = String(cleanArtist.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if stem.count >= 2 { tokens.append(stem) }
                }
            }
        }
        let seps = CharacterSet(charactersIn: "|丨｜/—–&· ")
        for seg in albumTitle.components(separatedBy: seps) {
            let s = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            for marker in ["演播", "出品", "播讲", "领衔演播", "工作室", "版"] {
                if s.hasSuffix(marker) && s.count > marker.count + 1 {
                    let stem = String(s.dropLast(marker.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if stem.count >= 2 && !noiseSegments.contains(stem.lowercased()) {
                        tokens.append(stem)
                    }
                }
            }
        }
        var seen: Set<String> = []
        return tokens.filter { t in
            let n = normalize(t)
            guard n.count >= 2 else { return false }
            return seen.insert(n).inserted
        }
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

        // 变体/引流词惩罚（仅当原喜马拉雅标题不含该词时惩罚）
        let srcLower = ximalayaTitle.lowercased()
        let candLower = (candidate.title + " " + candidate.teller).lowercased()
        for kw in variantKeywords {
            if candLower.contains(kw) && !srcLower.contains(kw) {
                score -= (kw == "同款" ? 90 : 55)
            }
        }

        // 演播 / 主播 / 原著作者匹配加分
        let hints = extractNarratorHints(artist: ximalayaArtist, albumTitle: ximalayaTitle)
        if !hints.isEmpty {
            let candPeople = normalize(candidate.teller + " " + candidate.author + " " + candidate.title)
            var matchedNarrator = false
            for h in hints {
                let nh = normalize(h)
                if nh.count >= 2 && candPeople.contains(nh) {
                    matchedNarrator = true
                    break
                }
            }
            if matchedNarrator {
                score += 45
            }
        }

        // 集数一致性与目标集可达性评分
        if candidate.count > 0 {
            if let ep = targetEpisode, ep > candidate.count + 5 {
                score -= 65
            } else if expectedTotal > 0 {
                let diffRatio = abs(Double(candidate.count - expectedTotal)) / Double(max(1, expectedTotal))
                if diffRatio <= 0.05 {
                    score += 30
                } else if diffRatio <= 0.20 {
                    score += 15
                } else if diffRatio > 0.55 {
                    score -= 15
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
                return a.0.count > b.0.count
            }
            .map { $0.0 }
    }

    public static func targetEpisodeNumber(for track: Track) -> Int? {
        if let ep = track.episode, ep > 0 { return ep }
        if let hint = XmlyIdentifiers.episodeHint(track.title), hint > 0 { return hint }
        if let pos = track.officialPosition, pos > 0 { return pos }
        if let ord = track.orderNo, ord > 0 { return ord }
        return nil
    }

    public static func extractChapterSubtitle(_ title: String, albumCore: String) -> String {
        var work = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !albumCore.isEmpty {
            let foldedCore = albumCore.precomposedStringWithCompatibilityMapping.lowercased()
            let foldedWork = work.precomposedStringWithCompatibilityMapping.lowercased()
            if foldedWork.hasPrefix(foldedCore) {
                work = String(foldedWork.dropFirst(foldedCore.count))
            } else {
                // 移除标题中带括号/书名号的专辑名
                work = foldedWork
                    .replacingOccurrences(of: "《\(foldedCore)》", with: "")
                    .replacingOccurrences(of: foldedCore, with: "")
            }
        }
        work = work.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(work.startIndex..<work.endIndex, in: work)
        work = episodePrefixRegex.stringByReplacingMatches(in: work, range: range, withTemplate: " ")
        return normalize(work)
    }

    public static func matchChapter(
        chapters: [TingyouChapter],
        track: Track
    ) -> (chapter: TingyouChapter, score: Int)? {
        guard !chapters.isEmpty else { return nil }
        let targetEp = targetEpisodeNumber(for: track)
        let albumCore = extractCoreTitle(track.album)
        let targetSub = extractChapterSubtitle(track.title, albumCore: albumCore)

        var best: (chapter: TingyouChapter, score: Int)?

        for ch in chapters {
            var score = 0
            let chEpHint = XmlyIdentifiers.episodeHint(ch.title)
            let epMatchesHint = (targetEp != nil && chEpHint == targetEp)
            let epMatchesIndex = (targetEp != nil && ch.index == targetEp)

            if epMatchesHint {
                score += 85
            } else if epMatchesIndex {
                score += 60
            } else if let targetEp, abs(ch.index - targetEp) <= 10 {
                // 允许片花/序章造成 ±10 集序号偏移，留给副标题精确匹配命中
                score += 12
            }

            let chSub = extractChapterSubtitle(ch.title, albumCore: albumCore)
            var subtitleMatched = false
            var subtitleContradicted = false
            if targetSub.count >= 2 && chSub.count >= 2 {
                if targetSub == chSub {
                    score += (epMatchesHint || epMatchesIndex) ? 65 : 115
                    subtitleMatched = true
                } else if targetSub.count >= 3 && chSub.count >= 3 && (chSub.contains(targetSub) || targetSub.contains(chSub)) {
                    score += 80
                    subtitleMatched = true
                } else if !epMatchesHint && targetSub.count >= 3 && chSub.count >= 3 {
                    // 无显式“第N集”标题（如相声/单口专辑）且两段剧集名毫无重叠时，抑制纯序号巧合误匹配
                    let shared = Set(targetSub).intersection(Set(chSub))
                    if shared.isEmpty {
                        subtitleContradicted = true
                        score -= 35
                    }
                }
            }

            // 如果既没匹配集号又没匹配副标题，跳过避免误选无关章节
            if !subtitleMatched && !epMatchesHint && !epMatchesIndex {
                continue
            }
            if subtitleContradicted && score < minimumChapterScore {
                continue
            }

            if track.duration > 30 && ch.duration > 0 {
                let diff = abs(ch.duration - track.duration)
                if diff <= 15 {
                    score += 25
                } else if diff <= 45 {
                    score += 12
                } else if !subtitleMatched && diff > track.duration * 0.55 {
                    score -= 15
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
