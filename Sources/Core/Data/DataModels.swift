import Foundation

public struct Bookmark: Identifiable, Equatable {
    public var id: String { track.id }
    public let track: Track
    public let positionMs: Int64
    public let createdAt: Int64

    public init(track: Track, positionMs: Int64, createdAt: Int64) {
        self.track = track
        self.positionMs = max(0, positionMs)
        self.createdAt = createdAt
    }

    public func toDictionary() -> [String: Any] {
        [
            "track": track.toStateDictionary(),
            "position": positionMs,
            "createdAt": createdAt,
        ]
    }

    public static func fromDictionary(_ value: [String: Any]) -> Bookmark? {
        guard let raw = value["track"] as? [String: Any] else { return nil }
        let rawIdStr = "\(raw["id"] ?? raw["number"] ?? "")"
        let cleanId = rawIdStr.split(separator: ":").last.map(String.init) ?? rawIdStr
        guard !cleanId.isEmpty,
              let track = try? Track(
                rawId: cleanId,
                title: (raw["title"] as? String) ?? "",
                artist: (raw["artist"] as? String) ?? "",
                album: (raw["album"] as? String) ?? "",
                albumId: (raw["album_id"] as? String) ?? "",
                duration: (raw["duration"] as? NSNumber)?.doubleValue ?? 0,
                coverUrl: (raw["cover_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
              ) else { return nil }
        return Bookmark(
            track: track,
            positionMs: (value["position"] as? NSNumber)?.int64Value ?? 0,
            createdAt: (value["createdAt"] as? NSNumber)?.int64Value ?? 0
        )
    }
}

public struct PlaySession: Equatable {
    public static let sessionWindow = 40

    public let track: Track
    public let queue: [Track]
    public let index: Int
    public let positionMs: Int64
    public let quality: String
    public let isAlbumQueue: Bool

    public init(track: Track, queue: [Track], index: Int, positionMs: Int64, quality: String, isAlbumQueue: Bool? = nil) {
        self.track = track
        self.queue = queue
        self.index = max(0, index)
        self.positionMs = max(0, positionMs)
        self.quality = quality
        self.isAlbumQueue = isAlbumQueue ?? (queue.count > 1 && !track.albumKey.isEmpty && queue.allSatisfy { $0.albumKey == track.albumKey })
    }

    public func toDictionary() -> [String: Any] {
        let windowed = Self.window(queue: queue, index: index)
        return [
            "track": Self.trackToDict(track),
            "index": index,
            "position_ms": positionMs,
            "quality": quality,
            "is_album_queue": isAlbumQueue,
            "queue": windowed.map { Self.trackToDict($0) },
        ]
    }

    public static func fromDictionary(_ value: [String: Any]?) -> PlaySession? {
        guard let value,
              let trackDict = value["track"] as? [String: Any],
              let track = trackFromDict(trackDict) else { return nil }
        let rows = (value["queue"] as? [[String: Any]]) ?? []
        var queue = rows.compactMap { trackFromDict($0) }
        if !queue.contains(where: { $0.id == track.id }) {
            queue.insert(track, at: 0)
        }
        let rawIdx = (value["index"] as? NSNumber)?.intValue ?? 0
        let resolvedIdx = queue.firstIndex(where: { $0.id == track.id }) ?? max(0, min(rawIdx, max(0, queue.count - 1)))
        return PlaySession(
            track: track,
            queue: queue,
            index: resolvedIdx,
            positionMs: max(0, (value["position_ms"] as? NSNumber)?.int64Value ?? 0),
            quality: ((value["quality"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "auto",
            isAlbumQueue: value["is_album_queue"] as? Bool
        )
    }

    private static func window(queue: [Track], index: Int) -> [Track] {
        guard queue.count > sessionWindow * 2 + 1 else { return queue }
        let centre = max(0, min(index, queue.count - 1))
        let from = max(0, centre - sessionWindow)
        let to = min(queue.count - 1, centre + sessionWindow)
        return Array(queue[from...to])
    }

    private static func trackToDict(_ track: Track) -> [String: Any] {
        var d: [String: Any] = [
            "number": track.number,
            "title": track.title,
            "artist": track.artist,
            "album": track.album,
            "album_id": track.albumKey,
            "duration": track.duration,
        ]
        d["order_no"] = track.orderNo ?? NSNull()
        if let position = track.officialPosition { d["official_position"] = position }
        d["episode"] = track.episode ?? NSNull()
        d["is_paid"] = track.isPaid ?? NSNull()
        d["is_authorized"] = track.isAuthorized ?? NSNull()
        d["cover_url"] = track.coverUrl ?? NSNull()
        return d
    }

    private static func trackFromDict(_ value: [String: Any]) -> Track? {
        guard let number = value["number"] as? String, !number.isEmpty else { return nil }
        return try? Track(
            rawId: number,
            title: (value["title"] as? String) ?? "",
            artist: (value["artist"] as? String) ?? "",
            album: (value["album"] as? String) ?? "",
            albumId: (value["album_id"] as? String) ?? "",
            duration: (value["duration"] as? NSNumber)?.doubleValue ?? 0,
            orderNo: (value["order_no"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
            episode: (value["episode"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
            officialPosition: (value["official_position"] as? NSNumber).flatMap { $0.intValue > 0 ? $0.intValue : nil },
            isPaid: value["is_paid"] as? Bool,
            isAuthorized: value["is_authorized"] as? Bool,
            coverUrl: (value["cover_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

public struct AccountSummary: Identifiable, Equatable {
    public var id: String { identity }
    public let identity: String
    public let uid: String
    public let deviceHint: String
    public let balance: Quota?
    public let paused: Bool
    public let primary: Bool
    public let active: Bool
    public let quotaRejected: Bool
    public let nickname: String
    public let avatarUrl: String?
    public let mobile: String
    public let followers: Int?
    public let following: Int?
    public let subscriptionCount: Int?
    public let rewardCooldownUntilMs: Int64
    public let rewardCappedToday: Bool

    public var displayName: String {
        nickname.isEmpty ? "用户 \(uid)" : nickname
    }

    public init(
        identity: String,
        uid: String,
        deviceHint: String,
        balance: Quota?,
        paused: Bool,
        primary: Bool,
        active: Bool,
        quotaRejected: Bool = false,
        nickname: String = "",
        avatarUrl: String? = nil,
        mobile: String = "",
        followers: Int? = nil,
        following: Int? = nil,
        subscriptionCount: Int? = nil,
        rewardCooldownUntilMs: Int64 = 0,
        rewardCappedToday: Bool = false
    ) {
        self.identity = identity
        self.uid = uid
        self.deviceHint = deviceHint
        self.balance = balance
        self.paused = paused
        self.primary = primary
        self.active = active
        self.quotaRejected = quotaRejected
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.mobile = mobile
        self.followers = followers
        self.following = following
        self.subscriptionCount = subscriptionCount
        self.rewardCooldownUntilMs = rewardCooldownUntilMs
        self.rewardCappedToday = rewardCappedToday
    }
}
