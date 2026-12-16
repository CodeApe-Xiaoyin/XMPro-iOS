import Foundation

public struct Track: Identifiable, Codable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let artist: String
    public let artistUid: String?
    public let album: String
    public let albumKey: String
    public let duration: Double
    public let orderNo: Int?
    public let episode: Int?
    public let officialPosition: Int?
    public let direction: Int
    public let audioExt: String?
    public let isPaid: Bool?
    public let isAuthorized: Bool?
    public let coverUrl: String?
    public let intro: String
    public let streamUrl: String?

    public var isCustomStream: Bool {
        id.hasPrefix("rss:") || (streamUrl?.isEmpty == false)
    }

    public var number: String {
        if let idx = id.firstIndex(of: ":") {
            return String(id[id.index(after: idx)...])
        }
        return id
    }

    public init(
        rawId: String,
        title: String = "",
        artist: String = "",
        artistUid: String? = nil,
        album: String = "",
        albumId: String = "",
        duration: Double = 0,
        orderNo: Int? = nil,
        episode: Int? = nil,
        officialPosition: Int? = nil,
        direction: Int = 0,
        audioExt: String? = nil,
        isPaid: Bool? = nil,
        isAuthorized: Bool? = nil,
        coverUrl: String? = nil,
        intro: String = "",
        streamUrl: String? = nil
    ) throws {
        let cleanId = try XmlyIdentifiers.identifier(rawId)
        self.id = "xmly:\(cleanId)"
        self.title = title
        self.artist = artist
        self.artistUid = artistUid.flatMap { $0.isEmpty ? nil : $0 }
        self.album = album
        self.albumKey = albumId.isEmpty ? "" : (try? XmlyIdentifiers.identifier(albumId)) ?? ""
        self.duration = duration
        self.orderNo = orderNo
        self.episode = episode
        self.officialPosition = officialPosition
        self.direction = direction
        self.audioExt = audioExt
        self.isPaid = isPaid
        self.isAuthorized = isAuthorized
        self.coverUrl = coverUrl
        self.intro = intro
        self.streamUrl = streamUrl.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// 专用于 RSS 订阅源 / 自定义直链音频的 Track 构造器（不要求喜马拉雅纯数字 ID）。
    public init(
        rssId: String,
        title: String,
        artist: String = "",
        album: String = "",
        albumKey: String,
        streamUrl: String,
        duration: Double = 0,
        orderNo: Int? = nil,
        episode: Int? = nil,
        officialPosition: Int? = nil,
        audioExt: String? = nil,
        coverUrl: String? = nil,
        intro: String = ""
    ) throws {
        let cleanUrl = try XmlyIdentifiers.mediaUri(streamUrl)
        let trimmedId = rssId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedId.isEmpty else {
            throw XmlyError("invalid_id", "自定义单集标识无效", definitive: true)
        }
        let trimmedAlbum = albumKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = trimmedId.hasPrefix("rss:") ? trimmedId : "rss:\(trimmedId)"
        self.title = title
        self.artist = artist
        self.artistUid = nil
        self.album = album
        self.albumKey = trimmedAlbum.isEmpty ? "" : (trimmedAlbum.hasPrefix("rss:") ? trimmedAlbum : "rss:\(trimmedAlbum)")
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.orderNo = orderNo
        self.episode = episode
        self.officialPosition = officialPosition
        self.direction = 0
        self.audioExt = audioExt
        self.isPaid = false
        self.isAuthorized = true
        self.coverUrl = coverUrl
        self.intro = intro
        self.streamUrl = cleanUrl
    }

    public static func fromStateDictionary(_ value: [String: Any]) -> Track? {
        let rawIdFull = (value["id"] as? String) ?? ""
        let rawNumber = (value["number"] as? String) ?? ""
        let title = (value["title"] as? String) ?? ""
        let artist = (value["artist"] as? String) ?? ""
        let album = (value["album"] as? String) ?? ""
        let albumId = (value["album_id"] as? String) ?? ""
        let duration = (value["duration"] as? NSNumber)?.doubleValue ?? 0
        let orderNo = (value["order_no"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil }
        let episode = (value["episode"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil }
        let officialPosition = (value["official_position"] as? NSNumber).flatMap { $0.intValue > 0 ? $0.intValue : nil }
        let coverUrl = (value["cover_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let intro = (value["intro"] as? String) ?? ""
        let streamUrl = (value["stream_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }

        if rawIdFull.hasPrefix("rss:") || streamUrl != nil {
            guard let streamUrl else { return nil }
            let idToken = !rawIdFull.isEmpty ? rawIdFull : "rss:\(rawNumber)"
            return try? Track(
                rssId: idToken,
                title: title,
                artist: artist,
                album: album,
                albumKey: albumId,
                streamUrl: streamUrl,
                duration: duration,
                orderNo: orderNo,
                episode: episode,
                officialPosition: officialPosition,
                audioExt: (value["audio_ext"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                coverUrl: coverUrl,
                intro: intro
            )
        }
        let idCandidate = !rawNumber.isEmpty ? rawNumber : (rawIdFull.split(separator: ":").last.map(String.init) ?? rawIdFull)
        guard !idCandidate.isEmpty else { return nil }
        return try? Track(
            rawId: idCandidate,
            title: title,
            artist: artist,
            album: album,
            albumId: albumId,
            duration: duration,
            orderNo: orderNo,
            episode: episode,
            officialPosition: officialPosition,
            isPaid: value["is_paid"] as? Bool,
            isAuthorized: value["is_authorized"] as? Bool,
            coverUrl: coverUrl,
            intro: intro
        )
    }

    public func toStateDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "id": id,
            "number": number,
            "title": title,
            "artist": artist,
            "album": album,
            "album_id": albumKey,
            "duration": duration,
            "intro": intro,
        ]
        if let orderNo { dict["order_no"] = orderNo }
        if let episode { dict["episode"] = episode }
        if let officialPosition { dict["official_position"] = officialPosition }
        if let isPaid { dict["is_paid"] = isPaid }
        if let isAuthorized { dict["is_authorized"] = isAuthorized }
        if let coverUrl { dict["cover_url"] = coverUrl }
        if let streamUrl { dict["stream_url"] = streamUrl }
        if let audioExt { dict["audio_ext"] = audioExt }
        return dict
    }
}

public struct Album: Identifiable, Codable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let artist: String
    public let artistUid: String?
    public let intro: String
    public let coverUrl: String?
    public let total: Int

    public init(
        rawId: String,
        title: String = "",
        artist: String = "",
        artistUid: String? = nil,
        intro: String = "",
        coverUrl: String? = nil,
        total: Int = 0
    ) throws {
        self.id = try XmlyIdentifiers.identifier(rawId)
        self.title = title
        self.artist = artist
        self.artistUid = artistUid.flatMap { $0.isEmpty ? nil : $0 }
        self.intro = intro
        self.coverUrl = coverUrl
        self.total = total
    }
}

public struct AlbumPage: Equatable {
    public let album: Album
    public let tracks: [Track]
    public let page: Int
    public let pageSize: Int
    public let total: Int

    public init(album: Album, tracks: [Track], page: Int, pageSize: Int, total: Int) {
        self.album = album
        self.tracks = tracks
        self.page = page
        self.pageSize = pageSize
        self.total = total
    }
}

public struct SearchPage: Equatable {
    public let tracks: [Track]
    public let albums: [Album]
    public let page: Int
    public let pageSize: Int
    public let total: Int
    public let kind: String

    public init(tracks: [Track], albums: [Album], page: Int, pageSize: Int, total: Int, kind: String) {
        self.tracks = tracks
        self.albums = albums
        self.page = page
        self.pageSize = pageSize
        self.total = total
        self.kind = kind
    }
}

public struct Quota: Codable, Equatable {
    public let remainingSeconds: Int
    public let newDevice: Bool
    public let checkedAtMs: Int64

    /// 单日有效展示听时上限为 24 小时（86400 秒），避免 UI 显示超过 24 小时。
    public var effectiveDisplaySeconds: Int {
        min(remainingSeconds, XmlyIdentifiers.maxUsageSeconds)
    }

    public init(remainingSeconds: Int, newDevice: Bool, checkedAtMs: Int64) {
        self.remainingSeconds = max(0, remainingSeconds)
        self.newDevice = newDevice
        self.checkedAtMs = checkedAtMs
    }

    public func toDictionary() -> [String: Any] {
        [
            "remainingSeconds": remainingSeconds,
            "newDevice": newDevice,
            "checkedAt": checkedAtMs,
        ]
    }

    public static func fromDictionary(_ dict: [String: Any]) -> Quota? {
        guard let rem = (dict["remainingSeconds"] as? NSNumber)?.intValue, rem >= 0 else { return nil }
        let newDev = (dict["newDevice"] as? Bool) ?? false
        let checked = (dict["checkedAt"] as? NSNumber)?.int64Value ?? 0
        return Quota(remainingSeconds: rem, newDevice: newDev, checkedAtMs: checked)
    }
}

public enum AudioSourceProvider: String, Codable, Equatable, CaseIterable, Identifiable {
    case ximalaya
    case tingyou
    case rss
    case local

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ximalaya: return "喜马拉雅"
        case .tingyou: return "听友听书"
        case .rss: return "RSS / URL"
        case .local: return "本地离线"
        }
    }

    public var shortBadge: String {
        switch self {
        case .ximalaya: return "喜马源"
        case .tingyou: return "听友源"
        case .rss: return "RSS"
        case .local: return "本地"
        }
    }
}

public enum CustomAlbumKind: String, Codable, Equatable {
    case rss
    case direct
    case ximalaya
}

/// 用户通过 URL / RSS / 喜马拉雅链接添加到「资料库」的自定义专辑节目。
public struct CustomPodcastAlbum: Identifiable, Equatable, Hashable {
    public let id: String
    public let kind: CustomAlbumKind
    public let sourceUrl: String
    public let title: String
    public let author: String
    public let intro: String
    public let coverUrl: String?
    public let ximalayaAlbumId: String?
    public let addedAtMs: Int64
    public let updatedAtMs: Int64
    public let episodes: [Track]

    public var episodeCount: Int {
        episodes.count
    }

    public init(
        id: String,
        kind: CustomAlbumKind,
        sourceUrl: String,
        title: String,
        author: String = "",
        intro: String = "",
        coverUrl: String? = nil,
        ximalayaAlbumId: String? = nil,
        addedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        updatedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        episodes: [Track] = []
    ) {
        self.id = id
        self.kind = kind
        self.sourceUrl = sourceUrl
        self.title = title
        self.author = author
        self.intro = intro
        self.coverUrl = coverUrl
        self.ximalayaAlbumId = ximalayaAlbumId
        self.addedAtMs = addedAtMs
        self.updatedAtMs = updatedAtMs
        self.episodes = episodes
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "id": id,
            "kind": kind.rawValue,
            "source_url": sourceUrl,
            "title": title,
            "author": author,
            "intro": intro,
            "added_at": addedAtMs,
            "updated_at": updatedAtMs,
            "episodes": episodes.map { $0.toStateDictionary() },
        ]
        if let coverUrl { d["cover_url"] = coverUrl }
        if let ximalayaAlbumId { d["xmly_album_id"] = ximalayaAlbumId }
        return d
    }

    public static func fromDictionary(_ value: [String: Any]) -> CustomPodcastAlbum? {
        guard let id = value["id"] as? String, !id.isEmpty,
              let sourceUrl = value["source_url"] as? String, !sourceUrl.isEmpty,
              let title = value["title"] as? String, !title.isEmpty else { return nil }
        let kind = CustomAlbumKind(rawValue: (value["kind"] as? String) ?? "rss") ?? .rss
        let rawEps = (value["episodes"] as? [[String: Any]]) ?? []
        let episodes = rawEps.compactMap { Track.fromStateDictionary($0) }
        return CustomPodcastAlbum(
            id: id,
            kind: kind,
            sourceUrl: sourceUrl,
            title: title,
            author: (value["author"] as? String) ?? "",
            intro: (value["intro"] as? String) ?? "",
            coverUrl: (value["cover_url"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            ximalayaAlbumId: (value["xmly_album_id"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            addedAtMs: (value["added_at"] as? NSNumber)?.int64Value ?? 0,
            updatedAtMs: (value["updated_at"] as? NSNumber)?.int64Value ?? 0,
            episodes: episodes
        )
    }
}

public enum PlaybackSourceStrategy: String, Codable, Equatable, CaseIterable, Identifiable {
    case auto
    case tingyouFirst
    case ximalayaOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: return "智能负载均衡"
        case .tingyouFirst: return "听友优先（防风控）"
        case .ximalayaOnly: return "仅喜马拉雅源"
        }
    }

    public var detail: String {
        switch self {
        case .auto: return "默认走喜马拉雅主源；未登录、风控冷却或播放异常时自动无缝切换至听友备用源。"
        case .tingyouFirst: return "优先使用听友免费播放源分担流量保护账号，未收录时自动回退至喜马拉雅。"
        case .ximalayaOnly: return "仅使用喜马拉雅官方线路，关闭备用源自动切换。"
        }
    }

    public static func of(_ raw: String?) -> PlaybackSourceStrategy {
        guard let raw, let matched = PlaybackSourceStrategy(rawValue: raw) else { return .auto }
        return matched
    }
}

public struct ResolvedAudio: Equatable {
    public let url: String
    public let headers: [String: String]
    public let requiresReward: Bool
    public let track: Track
    public let actualQuality: String
    public let accountIdentity: String
    public let provider: AudioSourceProvider
    public let failoverReason: String?

    public init(
        url: String,
        headers: [String: String] = [:],
        requiresReward: Bool,
        track: Track,
        actualQuality: String,
        accountIdentity: String,
        provider: AudioSourceProvider = .ximalaya,
        failoverReason: String? = nil
    ) {
        self.url = url
        self.headers = headers
        self.requiresReward = requiresReward
        self.track = track
        self.actualQuality = actualQuality
        self.accountIdentity = accountIdentity
        self.provider = provider
        self.failoverReason = failoverReason
    }

    public func withFailoverReason(_ reason: String?) -> ResolvedAudio {
        ResolvedAudio(
            url: url,
            headers: headers,
            requiresReward: requiresReward,
            track: track,
            actualQuality: actualQuality,
            accountIdentity: accountIdentity,
            provider: provider,
            failoverReason: reason
        )
    }
}

public struct HomeChannel: Identifiable, Equatable, Hashable {
    public var id: Int { pageId }
    public let pageId: Int
    public let title: String
    public init(pageId: Int, title: String) {
        self.pageId = pageId
        self.title = title
    }
}

public struct HomeTab: Identifiable, Equatable, Hashable {
    public var id: Int { tabId }
    public let tabId: Int
    public let title: String
    public init(tabId: Int, title: String) {
        self.tabId = tabId
        self.title = title
    }
}

public struct HomeAlbumStats: Equatable {
    public let score: Double?
    public let playCount: Int64?
    public let subscribeCount: Int?
    public let finished: Bool

    public init(score: Double? = nil, playCount: Int64? = nil, subscribeCount: Int? = nil, finished: Bool = false) {
        self.score = score
        self.playCount = playCount
        self.subscribeCount = subscribeCount
        self.finished = finished
    }
}

public struct HomeSection: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let albums: [Album]
    public let isRanking: Bool
    public let stats: [String: HomeAlbumStats]

    public init(title: String, albums: [Album], isRanking: Bool = false, stats: [String: HomeAlbumStats] = [:]) {
        self.id = "\(title)-\(isRanking)-\(albums.first?.id ?? "")"
        self.title = title
        self.albums = albums
        self.isRanking = isRanking
        self.stats = stats
    }
}

public struct HomeContent: Equatable {
    public let sections: [HomeSection]
    public let tabs: [HomeTab]
    public init(sections: [HomeSection], tabs: [HomeTab] = []) {
        self.sections = sections
        self.tabs = tabs
    }
}

public struct HomeSubcategory: Identifiable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

public struct HomeCategory: Identifiable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let subcategories: [HomeSubcategory]
    public init(id: Int, name: String, subcategories: [HomeSubcategory] = []) {
        self.id = id
        self.name = name
        self.subcategories = subcategories
    }
}

public struct HomeCategoryGroup: Identifiable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let categories: [HomeCategory]
    public init(id: Int, name: String, categories: [HomeCategory]) {
        self.id = id
        self.name = name
        self.categories = categories
    }
}

public struct CategoryAlbumPage: Equatable {
    public let albums: [Album]
    public let stats: [String: HomeAlbumStats]
    public let total: Int
    public let hasMore: Bool
    public init(albums: [Album], stats: [String: HomeAlbumStats], total: Int, hasMore: Bool) {
        self.albums = albums
        self.stats = stats
        self.total = total
        self.hasMore = hasMore
    }
}

public struct SubscriptionItem: Identifiable, Equatable {
    public var id: String { album.id }
    public let album: Album
    public let latestTitle: String
    public let unreadCount: Int
    public let updatedAt: Int64
    public init(album: Album, latestTitle: String, unreadCount: Int, updatedAt: Int64) {
        self.album = album
        self.latestTitle = latestTitle
        self.unreadCount = unreadCount
        self.updatedAt = updatedAt
    }
}

public struct SubscriptionPage: Equatable {
    public let items: [SubscriptionItem]
    public let hasMore: Bool
    public init(items: [SubscriptionItem], hasMore: Bool) {
        self.items = items
        self.hasMore = hasMore
    }
}

public struct FavoritePage: Equatable {
    public let items: [Track]
    public let hasMore: Bool
    public init(items: [Track], hasMore: Bool) {
        self.items = items
        self.hasMore = hasMore
    }
}

public struct UpdateItem: Identifiable, Equatable {
    public var id: String { track.id }
    public let track: Track
    public let publishedAt: Int64
    public init(track: Track, publishedAt: Int64) {
        self.track = track
        self.publishedAt = publishedAt
    }
}

public struct UpdatePage: Equatable {
    public let items: [UpdateItem]
    public let hasMore: Bool
    public let nextTimeline: Int64?
    public init(items: [UpdateItem], hasMore: Bool, nextTimeline: Int64?) {
        self.items = items
        self.hasMore = hasMore
        self.nextTimeline = nextTimeline
    }
}

public struct HistoryRecord: Identifiable, Equatable {
    public var id: String { track.id }
    public let track: Track
    public let positionSeconds: Double
    public let updatedAt: Int64
    public init(track: Track, positionSeconds: Double, updatedAt: Int64) {
        self.track = track
        self.positionSeconds = positionSeconds
        self.updatedAt = updatedAt
    }
}

public struct PlayPosition: Identifiable, Equatable {
    public var id: String { "\(track.id)@\(at)" }
    public let track: Track
    public let positionSeconds: Double
    public let at: Int64
    public var albumKey: String { track.albumKey }

    public init(track: Track, positionSeconds: Double, at: Int64) {
        self.track = track
        self.positionSeconds = positionSeconds
        self.at = at
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "id": track.id,
            "number": track.number,
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "album_id": track.albumKey,
            "duration": track.duration,
            "cover_url": track.coverUrl ?? "",
            "position": positionSeconds,
            "at": at,
        ]
        if let streamUrl = track.streamUrl { d["stream_url"] = streamUrl }
        return d
    }

    public static func fromDictionary(_ value: [String: Any]) -> PlayPosition? {
        guard let track = Track.fromStateDictionary(value) else { return nil }
        return PlayPosition(
            track: track,
            positionSeconds: (value["position"] as? NSNumber)?.doubleValue ?? 0,
            at: (value["at"] as? NSNumber)?.int64Value ?? 0
        )
    }
}

public struct Comment: Identifiable, Equatable {
    public let id: String
    public let uid: String
    public let nickname: String
    public let avatarUrl: String?
    public let content: String
    public let createdAt: String
    public let likes: Int
    public let replyCount: Int
    public let replies: [Comment]
    public var hasTime: Bool { !createdAt.isEmpty }

    public init(
        id: String = "",
        uid: String = "",
        nickname: String = "",
        avatarUrl: String? = nil,
        content: String = "",
        createdAt: String = "",
        likes: Int = 0,
        replyCount: Int = 0,
        replies: [Comment] = []
    ) {
        self.id = id.isEmpty ? UUID().uuidString : id
        self.uid = uid
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.content = content
        self.createdAt = createdAt
        self.likes = likes
        self.replyCount = replyCount
        self.replies = replies
    }
}

public struct CommentPage: Equatable {
    public let comments: [Comment]
    public let page: Int
    public let totalPages: Int
    public let total: Int
    public var hasMore: Bool { page < totalPages }

    public init(comments: [Comment], page: Int, totalPages: Int, total: Int) {
        self.comments = comments
        self.page = page
        self.totalPages = totalPages
        self.total = total
    }
}

public struct SocialUser: Identifiable, Equatable, Hashable {
    public var id: String { uid }
    public let uid: String
    public let nickname: String
    public let avatarUrl: String?
    public let followers: Int
    public let albums: Int
    public let intro: String

    public init(uid: String, nickname: String, avatarUrl: String? = nil, followers: Int = 0, albums: Int = 0, intro: String = "") {
        self.uid = uid
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.followers = followers
        self.albums = albums
        self.intro = intro
    }
}

public struct SocialCounts: Equatable {
    public let following: Int
    public let followers: Int
    public let subscriptions: Int
    public let albums: Int
    public let tracks: Int
    public init(following: Int = 0, followers: Int = 0, subscriptions: Int = 0, albums: Int = 0, tracks: Int = 0) {
        self.following = following
        self.followers = followers
        self.subscriptions = subscriptions
        self.albums = albums
        self.tracks = tracks
    }
}

public struct UserProfile: Equatable {
    public let uid: String
    public let nickname: String
    public let avatarUrl: String?
    public let intro: String
    public let followers: Int?
    public let following: Int?
    public let subscriptions: Int?

    public init(
        uid: String,
        nickname: String = "",
        avatarUrl: String? = nil,
        intro: String = "",
        followers: Int? = nil,
        following: Int? = nil,
        subscriptions: Int? = nil
    ) {
        self.uid = uid
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.intro = intro
        self.followers = followers
        self.following = following
        self.subscriptions = subscriptions
    }
}

public struct UserPage: Equatable {
    public let uid: String
    public let nickname: String
    public let avatarUrl: String?
    public let intro: String
    public let followers: Int
    public let following: Int
    public let albums: [Album]
    public let totalAlbums: Int

    public init(
        uid: String,
        nickname: String = "",
        avatarUrl: String? = nil,
        intro: String = "",
        followers: Int = 0,
        following: Int = 0,
        albums: [Album] = [],
        totalAlbums: Int = 0
    ) {
        self.uid = uid
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.intro = intro
        self.followers = followers
        self.following = following
        self.albums = albums
        self.totalAlbums = totalAlbums
    }
}

public struct LoginResult: Equatable {
    public let credentials: Credentials
    public let nickname: String
    public let avatarUrl: String?
    public let mobile: String

    public init(credentials: Credentials, nickname: String = "", avatarUrl: String? = nil, mobile: String = "") {
        self.credentials = credentials
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.mobile = mobile
    }
}

public struct AlbumSkipSegment: Equatable {
    public let albumId: String
    public let headMs: Int
    public let tailMs: Int
    public let recommendHeadMs: Int
    public let recommendTailMs: Int
    public let hasRecommend: Bool

    public var effectiveHeadMs: Int {
        (hasRecommend && recommendHeadMs > 0) ? recommendHeadMs : headMs
    }
    public var effectiveTailMs: Int {
        (hasRecommend && recommendTailMs > 0) ? recommendTailMs : tailMs
    }
    public var hasAnySkip: Bool { effectiveHeadMs > 0 || effectiveTailMs > 0 }

    public init(albumId: String, headMs: Int, tailMs: Int, recommendHeadMs: Int, recommendTailMs: Int, hasRecommend: Bool) {
        self.albumId = albumId
        self.headMs = headMs
        self.tailMs = tailMs
        self.recommendHeadMs = recommendHeadMs
        self.recommendTailMs = recommendTailMs
        self.hasRecommend = hasRecommend
    }
}

public struct RewardTier: Identifiable, Equatable {
    public var id: Int { index }
    public let index: Int
    public let seconds: Int
    public let label: String
    public let status: Int
    public let receiveTime: Int64

    public init(index: Int, seconds: Int, label: String, status: Int, receiveTime: Int64) {
        self.index = index
        self.seconds = seconds
        self.label = label
        self.status = status
        self.receiveTime = receiveTime
    }
}
