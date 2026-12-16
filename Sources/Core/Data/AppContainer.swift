import Foundation

public final class AppContainer {
    public static let maxSkipSeconds = 180
    public static let defaultSkipSeconds = 15
    private static let maxPositionsPerAlbum = 3
    private static let maxPositionRows = 120

    public let dataDirectory: URL
    public let store: AppStorage
    public let credentials: SecureCredentials
    public let http: XmlyHttp
    public let sourceRouter: PlaybackSourceRouter
    public let rssClient: RssPodcastClient
    public private(set) var downloads: DownloadManager!
    @MainActor private var claiming = false
    @MainActor private var retryClaimAfterByAccount: [String: Date] = [:]

    private struct AlbumMetadataEntry {
        let title: String
        let artist: String
        let artistUid: String?
        let coverUrl: String?
        let total: Int
        let cachedAt: Date
    }
    private let albumMetadataLock = NSLock()
    private var albumMetadataCache: [String: AlbumMetadataEntry] = [:]
    private static let maxAlbumMetadataCacheEntries = 64

    private let defaults: UserDefaults
    private let activeAccountKey = "xmpro.activeAccount"
    private let deviceIdKey = "xmpro.deviceId"

    public let deviceId: String

    public init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        let baseDir: URL
        if let directory {
            baseDir = directory
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            baseDir = docs.appendingPathComponent("xmpro", isDirectory: true)
        }
        self.dataDirectory = baseDir
        self.defaults = defaults
        self.store = (try? AppStorage(directory: baseDir)) ?? (try! AppStorage(directory: FileManager.default.temporaryDirectory.appendingPathComponent("xmpro_fallback")))
        self.credentials = SecureCredentials(directory: baseDir)
        self.http = XmlyHttp()
        self.sourceRouter = PlaybackSourceRouter()
        self.rssClient = RssPodcastClient()

        if let saved = defaults.string(forKey: deviceIdKey), !saved.isEmpty {
            self.deviceId = saved
        } else {
            let created = XmlyCrypto.randomUUIDv4()
            defaults.set(created, forKey: deviceIdKey)
            self.deviceId = created
        }

        self.downloads = DownloadManager(
            store: store,
            audioDirectory: baseDir.appendingPathComponent("audio", isDirectory: true),
            resolveTrack: { [weak self] track, quality in
                guard let self else { throw XmlyError("closed", "应用未就绪") }
                return try await self.resolveForDownload(track: track, quality: quality)
            },
            qualityProvider: { [weak self] in
                self?.playbackQuality() ?? "auto"
            }
        )

        loadActiveAccount()
    }

    public func resetConnections() {
        http.resetConnections()
        sourceRouter.resetConnections()
    }

    public func clearAlbumMetadataCache(keepingAlbumKey: String? = nil) {
        albumMetadataLock.withLock {
            if let keepingAlbumKey, !keepingAlbumKey.isEmpty, let kept = albumMetadataCache[keepingAlbumKey] {
                albumMetadataCache = [keepingAlbumKey: kept]
            } else {
                albumMetadataCache.removeAll()
            }
        }
    }

    /// 离线下载专用的多源负载均衡解析：账号未登录或触发风控时自动无缝切至听友备用源；RSS/直链直接返回直链。
    private func resolveForDownload(track: Track, quality: String) async throws -> ResolvedAudio {
        if let direct = track.streamUrl, !direct.isEmpty {
            return ResolvedAudio(
                url: direct,
                headers: ["User-Agent": XmlyUserAgent.mobileWeb],
                requiresReward: false,
                track: track,
                actualQuality: "rss_audio",
                accountIdentity: XmlyClient.anonymous,
                provider: .rss
            )
        }
        let identity = self.activeAccount
        let signedIn = (identity != nil)
        let inCooldown = isAccountInCooldown(identity)
        let routes = sourceRouter.planRoutes(
            strategy: sourceStrategy(),
            signedIn: signedIn,
            accountInCooldown: inCooldown,
            trackKnownPaid: track.isPaid
        )
        var lastError: Error?
        for (idx, provider) in routes.enumerated() {
            try Task.checkCancellation()
            let hasFallback = idx < routes.count - 1
            switch provider {
            case .ximalaya:
                do {
                    let res = try await self.client(identity).resolve(number: track.number, quality: quality, knownPaid: track.isPaid)
                    sourceRouter.health.recordSuccess(.ximalaya)
                    return res
                } catch let error as XmlyError {
                    lastError = error
                    if error.code == "rate_limited", let identity {
                        let delay = error.retryAfter ?? 3600
                        self.recordRateLimit(identity: identity, retryAfter: delay)
                    } else if error.code == "insufficient_quota", let identity {
                        self.markQuotaExhausted(identity: identity)
                    }
                    let impact = PlaybackSourceRouter.healthImpact(for: error, provider: .ximalaya, signedIn: signedIn)
                    if impact.shouldRecordFailure {
                        sourceRouter.health.recordFailure(
                            .ximalaya,
                            immediateCooldownSeconds: impact.immediateCooldownSeconds,
                            reason: error.localizedDescription
                        )
                    }
                    if !hasFallback || !PlaybackSourceRouter.isFailoverEligibleError(error) {
                        throw error
                    }
                } catch {
                    lastError = error
                    let impact = PlaybackSourceRouter.healthImpact(for: error, provider: .ximalaya, signedIn: signedIn)
                    if impact.shouldRecordFailure {
                        sourceRouter.health.recordFailure(.ximalaya, reason: error.localizedDescription)
                    }
                    if !hasFallback || !PlaybackSourceRouter.isFailoverEligibleError(error) {
                        throw error
                    }
                }
            case .tingyou:
                do {
                    let enriched = await enrichTrackAlbumMetadataIfNeeded(track)
                    let res = try await sourceRouter.tingyou.resolve(track: enriched.track, albumTotal: enriched.albumTotal)
                    sourceRouter.health.recordSuccess(.tingyou)
                    return res
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let impact = PlaybackSourceRouter.healthImpact(for: error, provider: .tingyou, signedIn: signedIn)
                    if impact.shouldRecordFailure {
                        sourceRouter.health.recordFailure(
                            .tingyou,
                            immediateCooldownSeconds: impact.immediateCooldownSeconds,
                            reason: error.localizedDescription
                        )
                    }
                    if lastError == nil { lastError = error }
                    if !hasFallback { throw lastError ?? error }
                }
            case .rss, .local:
                continue
            }
        }
        throw lastError ?? XmlyError("network", "音频解析失败")
    }

    /// 当 Track 缺少专辑名或主播名（例如旧持久化会话、离线下载或分集接口未返回 albumTitle）时，
    /// 通过有界内存缓存 + 公开只读专辑接口补齐真实专辑元信息，提升听友备用源匹配准确率。
    public func enrichTrackAlbumMetadataIfNeeded(_ track: Track) async -> (track: Track, albumTotal: Int) {
        let aid = track.albumKey
        guard !aid.isEmpty else { return (track, 0) }

        if let cached: AlbumMetadataEntry = albumMetadataLock.withLock({ albumMetadataCache[aid] }) {
            let filled = Self.fillMissingAlbumMetadata(
                on: track,
                title: cached.title,
                artist: cached.artist,
                artistUid: cached.artistUid,
                coverUrl: cached.coverUrl
            )
            return (filled, cached.total)
        }

        guard track.album.isEmpty || track.artist.isEmpty else {
            return (track, 0)
        }

        guard let page = try? await XmlyClient(http: http).album(albumId: aid, page: 1, pageSize: 1) else {
            return (track, 0)
        }
        let meta = page.album
        if !meta.title.isEmpty || !meta.artist.isEmpty || page.total > 0 {
            let entry = AlbumMetadataEntry(
                title: meta.title,
                artist: meta.artist,
                artistUid: meta.artistUid,
                coverUrl: meta.coverUrl,
                total: page.total,
                cachedAt: Date()
            )
            albumMetadataLock.withLock {
                if albumMetadataCache.count >= Self.maxAlbumMetadataCacheEntries,
                   albumMetadataCache[aid] == nil,
                   let oldest = albumMetadataCache.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                    albumMetadataCache.removeValue(forKey: oldest)
                }
                albumMetadataCache[aid] = entry
            }
        }
        let filled = Self.fillMissingAlbumMetadata(
            on: track,
            title: meta.title,
            artist: meta.artist,
            artistUid: meta.artistUid,
            coverUrl: meta.coverUrl
        )
        return (filled, page.total)
    }

    public static func fillMissingAlbumMetadata(
        on t: Track,
        title: String,
        artist: String,
        artistUid: String? = nil,
        coverUrl: String? = nil
    ) -> Track {
        let needsAlbum = t.album.isEmpty && !title.isEmpty
        let needsArtist = t.artist.isEmpty && !artist.isEmpty
        let needsUid = t.artistUid == nil && artistUid != nil
        let needsCover = t.coverUrl == nil && coverUrl != nil
        guard needsAlbum || needsArtist || needsUid || needsCover else { return t }
        return (try? Track(
            rawId: t.id,
            title: t.title,
            artist: needsArtist ? artist : t.artist,
            artistUid: t.artistUid ?? artistUid,
            album: needsAlbum ? title : t.album,
            albumId: t.albumKey,
            duration: t.duration,
            orderNo: t.orderNo,
            episode: t.episode,
            officialPosition: t.officialPosition,
            direction: t.direction,
            audioExt: t.audioExt,
            isPaid: t.isPaid,
            isAuthorized: t.isAuthorized,
            coverUrl: t.coverUrl ?? coverUrl,
            intro: t.intro
        )) ?? t
    }

    public func isAccountInCooldown(_ identity: String?, nowMs: Int64 = ServerClock.shared.now()) -> Bool {
        guard let identity, !identity.isEmpty,
              let record = (store.state()["accounts"] as? [String: Any])?[identity] as? [String: Any] else {
            return false
        }
        let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
        return cooldownUntilMs > nowMs
    }

    public func flushStorage() {
        store.flushNow()
    }

    public var activeAccount: String? {
        get { defaults.string(forKey: activeAccountKey) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: activeAccountKey)
            } else {
                defaults.removeObject(forKey: activeAccountKey)
            }
        }
    }

    public func client(_ identity: String?) throws -> XmlyClient {
        guard let identity else {
            return XmlyClient(http: http)
        }
        guard let cred = credentials.load(identity) else {
            throw XmlyError("missing_account", "请先登录原账号")
        }
        return XmlyClient(http: http, credentials: cred)
    }

    public func client(credentials parsed: Credentials) -> XmlyClient {
        XmlyClient(http: http, credentials: parsed)
    }

    // MARK: - Accounts

    public func signIn(rawInput: String) async throws -> String {
        let parsed = try Credentials.parse(rawInput)
        return try await signIn(credentials: parsed, makePrimary: true)
    }

    public func signIn(result: LoginResult, makePrimary: Bool) async throws -> String {
        let identity = try await signIn(credentials: result.credentials, makePrimary: makePrimary)
        if !result.nickname.isEmpty || result.avatarUrl != nil || !result.mobile.isEmpty {
            try? store.transaction { state in
                var accounts = (state["accounts"] as? [String: Any]) ?? [:]
                var record = (accounts[identity] as? [String: Any]) ?? [:]
                if !result.nickname.isEmpty { record["nickname"] = result.nickname }
                if let avatar = result.avatarUrl { record["avatar"] = avatar }
                if !result.mobile.isEmpty { record["mobile"] = self.maskMobile(result.mobile) }
                accounts[identity] = record
                state["accounts"] = accounts
            }
        }
        return identity
    }

    public func signIn(credentials parsed: Credentials, makePrimary: Bool) async throws -> String {
        var quota: Quota?
        var signInRateLimitDelay: TimeInterval?
        do {
            quota = try await client(credentials: parsed).quota(identity: parsed.identity)
        } catch let error as XmlyError {
            if error.code == "rate_limited" {
                signInRateLimitDelay = error.retryAfter ?? 3600
            }
        } catch {
            quota = nil
        }
        credentials.save(parsed)
        if makePrimary || activeAccount == nil {
            activeAccount = parsed.identity
        }
        try store.transaction(immediateDiskFlush: true) { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            var record = (accounts[parsed.identity] as? [String: Any]) ?? [:]
            record["uid"] = parsed.uid
            record["deviceHint"] = self.hint(parsed.deviceId)
            if let quota {
                record["quota"] = quota.toDictionary()
                record["rewardCheckedDay"] = XmlyRewards.beijingDayKey(ms: quota.checkedAtMs)
                record.removeValue(forKey: "quotaError")
            } else {
                record.removeValue(forKey: "quota")
                record["quotaError"] = true
            }
            if let delay = signInRateLimitDelay {
                let untilMs = ServerClock.shared.now() + Int64(max(delay, 30 * 60) * 1000)
                let existing = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
                record["rewardCooldownUntilMs"] = max(existing, untilMs)
            }
            record["rewardPaused"] = false
            record["archived"] = false
            if record["ledger"] == nil { record["ledger"] = [String: Any]() }
            accounts[parsed.identity] = record
            state["accounts"] = accounts
            if makePrimary || state["primaryAccountId"] == nil || state["primaryAccountId"] is NSNull {
                state["primaryAccountId"] = parsed.identity
            }
            state["activeAccountId"] = self.activeAccount ?? NSNull()
        }
        _ = try? await refreshProfile(identity: parsed.identity)
        return parsed.identity
    }

    public func accounts() -> [AccountSummary] {
        let state = store.state()
        guard let records = state["accounts"] as? [String: Any] else { return [] }
        let primary = (state["primaryAccountId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let active = activeAccount
        let today = XmlyRewards.beijingDayKey(ms: ServerClock.shared.now())
        var list: [AccountSummary] = []
        for (identity, rawRecord) in records {
            guard credentials.load(identity) != nil,
                  let record = rawRecord as? [String: Any] else { continue }
            let localName = (record["localName"] as? String) ?? ""
            let nick = localName.isEmpty ? ((record["nickname"] as? String) ?? "") : localName
            let quotaDict = record["quota"] as? [String: Any]
            let balance = quotaDict.flatMap { Quota.fromDictionary($0) }
            let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
            let cappedToday = (record["rewardCappedDay"] as? String) == today
            list.append(AccountSummary(
                identity: identity,
                uid: (record["uid"] as? String) ?? "",
                deviceHint: (record["deviceHint"] as? String) ?? "****",
                balance: balance,
                paused: (record["rewardPaused"] as? Bool) ?? false,
                primary: identity == primary,
                active: identity == active,
                quotaRejected: (record["quotaError"] as? Bool) ?? false,
                nickname: nick,
                avatarUrl: (record["avatar"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                mobile: (record["mobile"] as? String) ?? "",
                followers: (record["followers"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
                following: (record["following"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
                subscriptionCount: (record["subscriptionCount"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
                rewardCooldownUntilMs: cooldownUntilMs,
                rewardCappedToday: cappedToday
            ))
        }
        return list.sorted { a, b in
            if a.primary != b.primary { return a.primary }
            if a.active != b.active { return a.active }
            return a.uid < b.uid
        }
    }

    public func exportCookie(identity: String) throws -> String {
        guard let cred = credentials.load(identity) else {
            throw XmlyError("missing_account", "该账号的登录信息已失效，请重新登录")
        }
        return cred.cookie
    }

    public func switchAccount(identity: String) throws {
        guard credentials.load(identity) != nil else {
            throw XmlyError("missing_account", "请先登录该账号")
        }
        if activeAccount == identity { return }
        activeAccount = identity
        try store.transaction { state in
            state["activeAccountId"] = identity
        }
    }

    public func setPrimaryAccount(identity: String) throws {
        guard credentials.load(identity) != nil else {
            throw XmlyError("missing_account", "请先登录该账号")
        }
        activeAccount = identity
        try store.transaction { state in
            state["primaryAccountId"] = identity
            state["activeAccountId"] = identity
        }
    }

    public func signOut(identity: String?) {
        guard let identity else { return }
        XmlyClient.invalidateQuotaCache(for: identity)
        credentials.remove(identity)
        if activeAccount == identity { activeAccount = nil }
        try? store.transaction { state in
            if (state["activeAccountId"] as? String) == identity {
                state["activeAccountId"] = NSNull()
            }
        }
    }

    public func removeAccount(identity: String) {
        signOut(identity: identity)
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            accounts.removeValue(forKey: identity)
            state["accounts"] = accounts
            if accounts.isEmpty {
                state["primaryAccountId"] = NSNull()
                state["activeAccountId"] = NSNull()
                self.activeAccount = nil
                return
            }
            if (state["primaryAccountId"] as? String) == identity {
                let next = accounts.keys.first
                state["primaryAccountId"] = next ?? NSNull()
                if self.activeAccount == nil { self.activeAccount = next }
                state["activeAccountId"] = self.activeAccount ?? NSNull()
            }
        }
    }

    public func refreshProfile(identity: String) async throws -> UserProfile {
        let c = try client(identity)
        let profile = try await XmlyExperience(client: c).profile()
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            if !profile.nickname.isEmpty { record["nickname"] = profile.nickname }
            if let avatar = profile.avatarUrl { record["avatar"] = avatar }
            if !profile.intro.isEmpty { record["intro"] = profile.intro }
            if let f = profile.followers { record["followers"] = f }
            if let fl = profile.following { record["following"] = fl }
            if let s = profile.subscriptions { record["subscriptionCount"] = s }
            accounts[identity] = record
            state["accounts"] = accounts
        }
        return profile
    }

    public func renameAccount(identity: String, nickname: String) {
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            record["localName"] = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            accounts[identity] = record
            state["accounts"] = accounts
        }
    }

    public func refreshQuota(identity: String) async throws -> Quota {
        do {
            let quota = try await client(identity).quota(identity: identity)
            let today = XmlyRewards.beijingDayKey(ms: quota.checkedAtMs)
            try? store.transaction { state in
                var accounts = (state["accounts"] as? [String: Any]) ?? [:]
                guard var record = accounts[identity] as? [String: Any] else { return }
                record["quota"] = quota.toDictionary()
                record["rewardCheckedDay"] = today
                record.removeValue(forKey: "quotaError")
                accounts[identity] = record
                state["accounts"] = accounts
            }
            return quota
        } catch let error as XmlyError {
            if error.code == "rate_limited" {
                recordRateLimit(identity: identity, retryAfter: error.retryAfter ?? 3600)
            }
            throw error
        }
    }

    /// 当播放解析已从服务端拿到最新 0 听时状态时，同步落盘余额，避免设置页继续显示过期数值。
    public func markQuotaExhausted(identity: String, nowMs: Int64 = ServerClock.shared.now()) {
        let zero = Quota(remainingSeconds: 0, newDevice: false, checkedAtMs: nowMs)
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        updateAccountRecord(identity) { record in
            record["quota"] = zero.toDictionary()
            record["rewardCheckedDay"] = today
            record.removeValue(forKey: "quotaError")
        }
    }

    /// 真实上报 VIP 播放已消耗听时（`/lite-mobile/audi/func/v1/report`），避免长期“上报历史但 0 扣减”触发音频流替换风控。
    @discardableResult
    public func reportListeningDebit(identity: String, seconds: Int) async throws -> Quota? {
        let amount = min(seconds, XmlyIdentifiers.maxUsageSeconds)
        guard amount >= 1 else { return nil }
        let nowMs = ServerClock.shared.now()
        if let record = accountRecord(identity) {
            let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
            if nowMs < cooldownUntilMs {
                return nil
            }
        }
        do {
            let quota = try await client(identity).debit(
                identity: identity,
                seconds: amount,
                operationId: UUID().uuidString.lowercased()
            )
            let today = XmlyRewards.beijingDayKey(ms: quota.checkedAtMs)
            updateAccountRecord(identity) { record in
                record["quota"] = quota.toDictionary()
                record["rewardCheckedDay"] = today
                record.removeValue(forKey: "quotaError")
            }
            return quota
        } catch let error as XmlyError {
            if error.code == "rate_limited" {
                recordRateLimit(identity: identity, retryAfter: error.retryAfter ?? 3600)
            }
            throw error
        }
    }

    private func accountRecord(_ identity: String) -> [String: Any]? {
        (store.state()["accounts"] as? [String: Any])?[identity] as? [String: Any]
    }

    private func updateAccountRecord(
        _ identity: String,
        immediateDiskFlush: Bool = false,
        _ mutate: (inout [String: Any]) -> Void
    ) {
        try? store.transaction(immediateDiskFlush: immediateDiskFlush) { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            mutate(&record)
            accounts[identity] = record
            state["accounts"] = accounts
        }
    }

    /// 持久化记录服务端下发的风控/频繁操作冷却时间，冷却期内彻底拦截所有领取请求，到期后自动恢复。
    public func recordRateLimit(identity: String, retryAfter: TimeInterval, nowMs: Int64 = ServerClock.shared.now()) {
        let clampedDelay = max(retryAfter, 30 * 60)
        let untilMs = nowMs + Int64(clampedDelay * 1000)
        try? store.transaction(immediateDiskFlush: true) { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            var record = (accounts[identity] as? [String: Any]) ?? ["uid": identity]
            let existing = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
            record["rewardCooldownUntilMs"] = max(existing, untilMs)
            accounts[identity] = record
            state["accounts"] = accounts
        }
    }

    /// 判断当前是否应当发起自动听时检查/领取（严格按北京时间跨日与低水位控制，避免高频请求）。
    public func shouldRunAutoClaim(
        identity: String,
        nowMs: Int64 = ServerClock.shared.now(),
        forceSameDay: Bool = false
    ) -> Bool {
        guard autoClaim(), activeAccount == identity,
              let record = accountRecord(identity),
              record["rewardPaused"] as? Bool != true else {
            return false
        }
        let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
        if nowMs < cooldownUntilMs {
            return false
        }
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        if !forceSameDay && (record["rewardCappedDay"] as? String) == today {
            return false
        }
        let checkedDay = (record["rewardCheckedDay"] as? String) ?? ""
        let lastAttemptAtMs = (record["rewardLastAttemptAtMs"] as? NSNumber)?.int64Value ?? 0
        if checkedDay != today {
            // 跨零点进入新的一天（或从未核验）：仅保留 60 秒防并发抖动
            return forceSameDay || (nowMs - lastAttemptAtMs >= 60_000)
        }
        if let quotaDict = record["quota"] as? [String: Any],
           let balance = Quota.fromDictionary(quotaDict),
           balance.remainingSeconds >= XmlyRewards.autoClaimLowWaterSeconds {
            // 当日已核验且余额充足（≥ 4 小时），完全不再发福利请求
            return false
        }
        return forceSameDay || (nowMs - lastAttemptAtMs >= XmlyRewards.minSameDayAttemptIntervalMs)
    }

    private func formatCooldownMessage(remainingSeconds: TimeInterval) -> String {
        let secs = max(60, Int(ceil(remainingSeconds)))
        if secs >= 3600 {
            let hours = (secs + 1800) / 3600
            return "账号处于风控冷却中，请约 \(hours) 小时后再试"
        }
        let mins = max(1, (secs + 59) / 60)
        return "请求过于频繁，请 \(mins) 分钟后再试"
    }

    private func submitReward(
        _ rewards: XmlyRewards,
        identity: String,
        today: String,
        nowMs: Int64
    ) async throws {
        do {
            _ = try await rewards.claim()
        } catch let error as XmlyError {
            if error.code == "rate_limited" {
                let delay = max(error.retryAfter ?? 1800, 1800)
                recordRateLimit(identity: identity, retryAfter: delay, nowMs: nowMs)
            } else if error.code == "reward_rejected" {
                // 服务端明确拒绝（如今日已达上限）：锁定到次日北京时间 00:00 再试，不永久暂停
                updateAccountRecord(identity, immediateDiskFlush: true) { record in
                    record["rewardCappedDay"] = today
                }
            } else if !error.definitive {
                updateAccountRecord(identity, immediateDiskFlush: true) { record in
                    record["rewardPaused"] = true
                }
            }
            throw error
        } catch {
            updateAccountRecord(identity, immediateDiskFlush: true) { record in
                record["rewardPaused"] = true
            }
            throw error
        }
    }

    @MainActor
    public func claimOnce(identity: String) async throws -> Quota {
        try await claimRewards(identity: identity, automatic: false, forceSameDay: true)
    }

    public func resumeRewards(identity: String) {
        let nowMs = ServerClock.shared.now()
        updateAccountRecord(identity, immediateDiskFlush: true) { record in
            record["rewardPaused"] = false
            record.removeValue(forKey: "rewardCappedDay")
            let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
            if cooldownUntilMs <= nowMs {
                record.removeValue(forKey: "rewardCooldownUntilMs")
            }
        }
    }

    @MainActor
    public func refreshRewards(identity: String, forceSameDay: Bool = false) async throws -> Quota {
        try await claimRewards(identity: identity, automatic: true, forceSameDay: forceSameDay)
    }

    /// 播放 VIP 声音遇到听时不足或跨零点授权失效时，按需静默补领 1 次（每天最多触发 1 次）。
    @MainActor
    public func claimForPlaybackIfNeeded(identity: String) async throws -> Quota? {
        guard !claiming, autoClaim(), activeAccount == identity,
              let record = accountRecord(identity),
              record["rewardPaused"] as? Bool != true else {
            return nil
        }
        let nowMs = ServerClock.shared.now()
        let cooldownUntilMs = (record["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
        if nowMs < cooldownUntilMs { return nil }
        if let until = retryClaimAfterByAccount[identity], until > Date() { return nil }
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        if (record["rewardCappedDay"] as? String) == today { return nil }
        if (record["rewardClaimedDay"] as? String) == today { return nil }

        claiming = true
        defer { claiming = false }
        updateAccountRecord(identity) { rec in
            rec["rewardLastAttemptAtMs"] = nowMs
        }
        let apiClient = try client(identity)
        let rewards = XmlyRewards(client: apiClient)
        do {
            try await submitReward(rewards, identity: identity, today: today, nowMs: nowMs)
            updateAccountRecord(identity, immediateDiskFlush: true) { rec in
                rec["rewardClaimedDay"] = today
                rec["rewardCheckedDay"] = today
                rec.removeValue(forKey: "rewardCappedDay")
                rec["rewardPaused"] = false
            }
            apiClient.invalidateQuotaCache()
            return try await refreshQuota(identity: identity)
        } catch let error as XmlyError {
            if let delay = error.retryAfter {
                retryClaimAfterByAccount[identity] = Date().addingTimeInterval(delay)
            }
            throw error
        }
    }

    @MainActor
    private func claimRewards(identity: String, automatic: Bool, forceSameDay: Bool) async throws -> Quota {
        guard !claiming else { throw XmlyError("busy", "正在领取听时，请稍后再试") }
        let nowMs = ServerClock.shared.now()
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        let record = accountRecord(identity)

        let cooldownUntilMs = (record?["rewardCooldownUntilMs"] as? NSNumber)?.int64Value ?? 0
        if nowMs < cooldownUntilMs {
            let remaining = Double(cooldownUntilMs - nowMs) / 1000.0
            throw XmlyError("rate_limited", formatCooldownMessage(remainingSeconds: remaining), retryAfter: remaining, definitive: true)
        }
        if let until = retryClaimAfterByAccount[identity], until > Date() {
            let remaining = until.timeIntervalSinceNow
            throw XmlyError("rate_limited", formatCooldownMessage(remainingSeconds: remaining), retryAfter: remaining, definitive: true)
        }
        if automatic {
            guard autoClaim(), activeAccount == identity,
                  record?["rewardPaused"] as? Bool != true else {
                throw XmlyError("claim_paused", "自动领取已暂停", definitive: true)
            }
            if !shouldRunAutoClaim(identity: identity, nowMs: nowMs, forceSameDay: forceSameDay) {
                if let quotaDict = record?["quota"] as? [String: Any],
                   let cached = Quota.fromDictionary(quotaDict) {
                    return cached
                }
                throw XmlyError("claim_skipped", "今日听时已核验，暂无需重复领取", definitive: true)
            }
        }

        claiming = true
        defer { claiming = false }
        updateAccountRecord(identity) { rec in
            rec["rewardLastAttemptAtMs"] = nowMs
        }
        let apiClient = try client(identity)
        let rewards = XmlyRewards(client: apiClient)
        do {
            if !automatic {
                let current = try await refreshQuota(identity: identity)
                let claimedToday = (accountRecord(identity)?["rewardClaimedDay"] as? String) == today
                if current.remainingSeconds >= XmlyRewards.maxDailyBalanceSeconds && claimedToday {
                    throw XmlyError("already_full", "今日听时已达 24 小时上限，无需重复叠加", definitive: true)
                }
                try await submitReward(rewards, identity: identity, today: today, nowMs: nowMs)
                updateAccountRecord(identity, immediateDiskFlush: true) { rec in
                    rec["rewardClaimedDay"] = today
                    rec["rewardCheckedDay"] = today
                    rec["rewardPaused"] = false
                    rec.removeValue(forKey: "rewardCappedDay")
                }
                apiClient.invalidateQuotaCache()
                return try await refreshQuota(identity: identity)
            }
            return try await XmlyRewards.runPass(isEnabled: {
                self.autoClaim() && self.activeAccount == identity
            }, quota: {
                try await self.refreshQuota(identity: identity)
            }, submit: {
                try await self.submitReward(rewards, identity: identity, today: today, nowMs: nowMs)
            }, onClaimSucceeded: {
                self.updateAccountRecord(identity, immediateDiskFlush: true) { rec in
                    rec["rewardClaimedDay"] = today
                    rec["rewardCheckedDay"] = today
                    rec.removeValue(forKey: "rewardCappedDay")
                    rec["rewardPaused"] = false
                }
                apiClient.invalidateQuotaCache()
            })
        } catch let error as XmlyError {
            if let delay = error.retryAfter {
                retryClaimAfterByAccount[identity] = Date().addingTimeInterval(delay)
            }
            throw error
        }
    }

    // MARK: - Bookmarks, Positions & PlaySession

    public func customAlbums() -> [CustomPodcastAlbum] {
        guard let rows = store.state()["customAlbums"] as? [[String: Any]] else { return [] }
        return rows.compactMap { CustomPodcastAlbum.fromDictionary($0) }
            .sorted { $0.updatedAtMs > $1.updatedAtMs }
    }

    @discardableResult
    public func saveCustomAlbum(_ album: CustomPodcastAlbum) -> [CustomPodcastAlbum] {
        try? store.transaction(immediateDiskFlush: true) { state in
            var rows = (state["customAlbums"] as? [[String: Any]]) ?? []
            rows.removeAll { ($0["id"] as? String) == album.id || ($0["source_url"] as? String) == album.sourceUrl }
            rows.insert(album.toDictionary(), at: 0)
            state["customAlbums"] = rows
        }
        return customAlbums()
    }

    @discardableResult
    public func removeCustomAlbum(id: String) -> [CustomPodcastAlbum] {
        try? store.transaction(immediateDiskFlush: true) { state in
            var rows = (state["customAlbums"] as? [[String: Any]]) ?? []
            rows.removeAll { ($0["id"] as? String) == id }
            state["customAlbums"] = rows
        }
        return customAlbums()
    }

    private func effectiveLibraryBucket() -> String {
        activeAccount ?? "_local_guest"
    }

    public func bookmarks() -> [Bookmark] {
        let identity = effectiveLibraryBucket()
        guard let library = store.state()["library"] as? [String: Any],
              let account = library[identity] as? [String: Any],
              let items = account["bookmarks"] as? [[String: Any]] else { return [] }
        return items.compactMap { Bookmark.fromDictionary($0) }.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    public func addBookmark(track: Track, positionMs: Int64) -> [Bookmark] {
        let identity = effectiveLibraryBucket()
        let pos = max(0, positionMs)
        try? store.transaction(immediateDiskFlush: true) { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            var account = (library[identity] as? [String: Any]) ?? [:]
            let existing = (account["bookmarks"] as? [[String: Any]]) ?? []
            var kept = existing.filter { Bookmark.fromDictionary($0)?.track.id != track.id }
            kept.append(Bookmark(track: track, positionMs: pos, createdAt: Int64(Date().timeIntervalSince1970 * 1000)).toDictionary())
            account["bookmarks"] = kept
            library[identity] = account
            state["library"] = library
        }
        return bookmarks()
    }

    @discardableResult
    public func removeBookmark(trackId: String) -> [Bookmark] {
        let identity = effectiveLibraryBucket()
        try? store.transaction(immediateDiskFlush: true) { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            guard var account = library[identity] as? [String: Any],
                  let existing = account["bookmarks"] as? [[String: Any]] else { return }
            account["bookmarks"] = existing.filter { Bookmark.fromDictionary($0)?.track.id != trackId }
            library[identity] = account
            state["library"] = library
        }
        return bookmarks()
    }

    public func positions() -> [PlayPosition] {
        let identity = effectiveLibraryBucket()
        guard let library = store.state()["library"] as? [String: Any],
              let account = library[identity] as? [String: Any],
              let items = account["positions"] as? [[String: Any]] else { return [] }
        return items.compactMap { PlayPosition.fromDictionary($0) }
    }

    @discardableResult
    public func rememberPosition(track: Track, positionSeconds: Double) -> [PlayPosition] {
        guard !track.albumKey.isEmpty, positionSeconds.isFinite else {
            return positions()
        }
        let identity = effectiveLibraryBucket()
        let pos = max(0, min(positionSeconds, 2_147_483_647))
        let entry = PlayPosition(track: track, positionSeconds: pos, at: Int64(Date().timeIntervalSince1970 * 1000)).toDictionary()
        try? store.transaction { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            var account = (library[identity] as? [String: Any]) ?? [:]
            let existing = (account["positions"] as? [[String: Any]]) ?? []
            var perAlbum: [String: Int] = [track.albumKey: 1]
            var kept: [[String: Any]] = [entry]
            for row in existing {
                let rowAlbum = (row["album_id"] as? String) ?? ""
                let rowNum = (row["number"] as? String) ?? ""
                if rowAlbum == track.albumKey && rowNum == track.number { continue }
                let count = perAlbum[rowAlbum] ?? 0
                if count >= Self.maxPositionsPerAlbum { continue }
                perAlbum[rowAlbum] = count + 1
                kept.append(row)
                if kept.count >= Self.maxPositionRows { break }
            }
            account["positions"] = kept
            library[identity] = account
            state["library"] = library
        }
        return positions()
    }

    public func playSession() -> PlaySession? {
        PlaySession.fromDictionary(store.state()["queue"] as? [String: Any])
    }

    public func savePlaySession(_ session: PlaySession?) {
        try? store.transaction { state in
            state["queue"] = session?.toDictionary() ?? [String: Any]()
        }
    }

    // MARK: - Settings

    public func autoClaim() -> Bool {
        (settingsDict()["autoClaim"] as? Bool) ?? true
    }

    public func setAutoClaim(_ enabled: Bool) {
        updateSettings { $0["autoClaim"] = enabled }
    }

    public func themeMode() -> String {
        ((appearanceDict()["themeMode"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "system"
    }

    public func setThemeMode(_ mode: String) {
        updateAppearance { $0["themeMode"] = mode }
    }

    public func oledBlack() -> Bool {
        (appearanceDict()["oledBlack"] as? Bool) ?? false
    }

    public func setOledBlack(_ enabled: Bool) {
        updateAppearance { $0["oledBlack"] = enabled }
    }

    public func seedColor() -> UInt32 {
        if let n = appearanceDict()["seedColor"] as? NSNumber {
            let v = UInt32(bitPattern: Int32(truncatingIfNeeded: n.int64Value))
            // 将旧版默认珊瑚红自动迁移为全新 Apple 播客紫 (#8C2CF8)
            if v != 0 && v != 0xFFE57373 { return v }
        }
        return 0xFF8C2CF8
    }

    public func setSeedColor(_ argb: UInt32) {
        updateAppearance { $0["seedColor"] = Int(Int32(bitPattern: argb)) }
    }

    public func playbackQuality() -> String {
        ((playbackDict()["quality"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "auto"
    }

    public func setPlaybackQuality(_ quality: String) {
        updatePlayback { $0["quality"] = quality }
    }

    public func effectPreset() -> String {
        ((playbackDict()["effectPreset"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "off"
    }

    public func effectStrength() -> Int {
        max(0, min(100, (playbackDict()["effectStrength"] as? NSNumber)?.intValue ?? 50))
    }

    public func setEffect(preset: String, strength: Int) {
        updatePlayback {
            $0["effectPreset"] = preset
            $0["effectStrength"] = max(0, min(100, strength))
        }
    }

    public func playVolume() -> Float {
        let v = (playbackDict()["volume"] as? NSNumber)?.floatValue ?? 1.0
        return max(0, min(1, v))
    }

    public func setPlayVolume(_ volume: Float) {
        updatePlayback { $0["volume"] = Double(max(0, min(1, volume))) }
    }

    public func playSpeed() -> Float {
        let v = (playbackDict()["speed"] as? NSNumber)?.floatValue ?? 1.0
        return v.isFinite ? max(0.5, min(3.0, v)) : 1.0
    }

    public func setPlaySpeed(_ speed: Float) {
        updatePlayback { $0["speed"] = Double(max(0.5, min(3.0, speed))) }
    }

    public func skipTrimEnabled() -> Bool {
        (playbackDict()["skipTrim"] as? Bool) ?? false
    }

    public func skipTrimMode() -> String {
        ((playbackDict()["skipMode"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "smart"
    }

    public func introSkipSeconds() -> Int {
        max(0, min(Self.maxSkipSeconds, (playbackDict()["introSeconds"] as? NSNumber)?.intValue ?? Self.defaultSkipSeconds))
    }

    public func outroSkipSeconds() -> Int {
        max(0, min(Self.maxSkipSeconds, (playbackDict()["outroSeconds"] as? NSNumber)?.intValue ?? Self.defaultSkipSeconds))
    }

    public func setSkipTrim(enabled: Bool, intro: Int, outro: Int, mode: String) {
        updatePlayback {
            $0["skipTrim"] = enabled
            $0["skipMode"] = (mode == "manual") ? "manual" : "smart"
            $0["introSeconds"] = max(0, min(Self.maxSkipSeconds, intro))
            $0["outroSeconds"] = max(0, min(Self.maxSkipSeconds, outro))
        }
    }

    public func danmakuEnabled() -> Bool {
        (playbackDict()["danmaku"] as? Bool) ?? true
    }

    public func setDanmakuEnabled(_ enabled: Bool) {
        updatePlayback { $0["danmaku"] = enabled }
    }

    public func sourceStrategy() -> PlaybackSourceStrategy {
        PlaybackSourceStrategy.of(playbackDict()["sourceStrategy"] as? String)
    }

    public func setSourceStrategy(_ strategy: PlaybackSourceStrategy) {
        updatePlayback { $0["sourceStrategy"] = strategy.rawValue }
    }

    public func preloadNextEnabled() -> Bool {
        (playbackDict()["preloadNext"] as? Bool) ?? true
    }

    public func setPreloadNextEnabled(_ enabled: Bool) {
        updatePlayback { $0["preloadNext"] = enabled }
    }

    public func forcePlaybackEnabled() -> Bool {
        (playbackDict()["forcePlayback"] as? Bool) ?? false
    }

    public func setForcePlaybackEnabled(_ enabled: Bool) {
        updatePlayback { $0["forcePlayback"] = enabled }
    }

    public func listeningTabOrder() -> [String] {
        guard let raw = settingsDict()["listeningTabs"] as? String, !raw.isEmpty else { return [] }
        return raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    public func setListeningTabOrder(_ order: [String]) {
        updateSettings { $0["listeningTabs"] = order.joined(separator: ",") }
    }

    public func channelPreferences() -> ([Int], Set<Int>) {
        guard let node = settingsDict()["homeChannels"] as? [String: Any] else { return ([], []) }
        let order = ((node["order"] as? [NSNumber]) ?? []).map { $0.intValue }.filter { $0 != 0 }
        let hidden = Set(((node["hidden"] as? [NSNumber]) ?? []).map { $0.intValue }.filter { $0 != 0 })
        return (order, hidden)
    }

    public func setChannelPreferences(order: [Int], hidden: Set<Int>) {
        updateSettings {
            $0["homeChannels"] = [
                "order": order,
                "hidden": Array(hidden),
            ]
        }
    }

    // MARK: - Backup Bridge

    public func storageState() -> [String: Any] { store.state() }
    public func credentialIdentities() -> [String] { credentials.identities() }
    public func credentialsFor(_ identity: String) -> Credentials? { credentials.load(identity) }
    public func saveCredentials(_ value: Credentials) { credentials.save(value) }

    public func replaceState(_ next: [String: Any]) throws {
        try AppStorage.validate(next)
        try store.transaction(immediateDiskFlush: true) { current in
            let localDownloads = current["downloads"]
            current = next
            current["downloads"] = localDownloads
        }
        XmlyClient.invalidateQuotaCache()
        loadActiveAccount()
    }

    public func loadActiveAccount() {
        let stateId = (store.state()["activeAccountId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let stateId, credentials.load(stateId) != nil {
            activeAccount = stateId
        } else if let cur = activeAccount, credentials.load(cur) != nil {
            // keep current
        } else {
            activeAccount = nil
        }
    }

    // MARK: - Internal Helpers

    private func settingsDict() -> [String: Any] {
        (store.state()["settings"] as? [String: Any]) ?? [:]
    }

    private func appearanceDict() -> [String: Any] {
        (settingsDict()["appearance"] as? [String: Any]) ?? [:]
    }

    private func playbackDict() -> [String: Any] {
        (settingsDict()["playback"] as? [String: Any]) ?? [:]
    }

    private func updateSettings(_ change: (inout [String: Any]) -> Void) {
        try? store.transaction { state in
            var s = (state["settings"] as? [String: Any]) ?? [:]
            change(&s)
            state["settings"] = s
        }
    }

    private func updateAppearance(_ change: (inout [String: Any]) -> Void) {
        updateSettings { s in
            var a = (s["appearance"] as? [String: Any]) ?? [:]
            change(&a)
            s["appearance"] = a
        }
    }

    private func updatePlayback(_ change: (inout [String: Any]) -> Void) {
        updateSettings { s in
            var p = (s["playback"] as? [String: Any]) ?? [:]
            change(&p)
            s["playback"] = p
        }
    }

    private func hint(_ deviceId: String) -> String {
        deviceId.count <= 4 ? "****" : "…" + deviceId.suffix(4)
    }

    private func maskMobile(_ mobile: String) -> String {
        mobile.count >= 7 ? "\(mobile.prefix(3))****\(mobile.suffix(4))" : mobile
    }
}
