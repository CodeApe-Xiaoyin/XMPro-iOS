import Foundation

public struct SourceHealthSnapshot: Equatable {
    public let ximalayaHealthy: Bool
    public let ximalayaCooldownRemainingSec: Int
    public let tingyouHealthy: Bool
    public let tingyouCooldownRemainingSec: Int
    public let lastSwitchReason: String?

    public init(
        ximalayaHealthy: Bool,
        ximalayaCooldownRemainingSec: Int,
        tingyouHealthy: Bool,
        tingyouCooldownRemainingSec: Int,
        lastSwitchReason: String?
    ) {
        self.ximalayaHealthy = ximalayaHealthy
        self.ximalayaCooldownRemainingSec = ximalayaCooldownRemainingSec
        self.tingyouHealthy = tingyouHealthy
        self.tingyouCooldownRemainingSec = tingyouCooldownRemainingSec
        self.lastSwitchReason = lastSwitchReason
    }
}

/// 线程安全的多播放源健康与熔断追踪器。
public final class SourceHealthTracker {
    private let lock = NSLock()
    private var degradedUntil: [AudioSourceProvider: Date] = [:]
    private var consecutiveFailures: [AudioSourceProvider: Int] = [:]
    private var lastReason: String?

    public init() {}

    public func isHealthy(_ provider: AudioSourceProvider, now: Date = Date()) -> Bool {
        lock.withLock {
            guard let until = degradedUntil[provider] else { return true }
            if now >= until {
                degradedUntil.removeValue(forKey: provider)
                consecutiveFailures[provider] = 0
                return true
            }
            return false
        }
    }

    public func recordSuccess(_ provider: AudioSourceProvider) {
        lock.withLock {
            consecutiveFailures[provider] = 0
            degradedUntil.removeValue(forKey: provider)
        }
    }

    public func recordFailure(
        _ provider: AudioSourceProvider,
        immediateCooldownSeconds: TimeInterval? = nil,
        transientThreshold: Int = 2,
        transientCooldownSeconds: TimeInterval = 5 * 60,
        reason: String? = nil,
        now: Date = Date()
    ) {
        lock.withLock {
            let count = (consecutiveFailures[provider] ?? 0) + 1
            consecutiveFailures[provider] = count
            if let reason, !reason.isEmpty {
                lastReason = reason
            }
            if let immediate = immediateCooldownSeconds, immediate > 0 {
                let target = now.addingTimeInterval(immediate)
                if let existing = degradedUntil[provider] {
                    degradedUntil[provider] = max(existing, target)
                } else {
                    degradedUntil[provider] = target
                }
            } else if count >= max(1, transientThreshold) {
                let target = now.addingTimeInterval(transientCooldownSeconds)
                if let existing = degradedUntil[provider] {
                    degradedUntil[provider] = max(existing, target)
                } else {
                    degradedUntil[provider] = target
                }
            }
        }
    }

    public func reset() {
        lock.withLock {
            degradedUntil.removeAll()
            consecutiveFailures.removeAll()
            lastReason = nil
        }
    }

    public func snapshot(now: Date = Date()) -> SourceHealthSnapshot {
        lock.withLock {
            func rem(_ p: AudioSourceProvider) -> Int {
                guard let u = degradedUntil[p], u > now else { return 0 }
                return Int(ceil(u.timeIntervalSince(now)))
            }
            let xRem = rem(.ximalaya)
            let tRem = rem(.tingyou)
            return SourceHealthSnapshot(
                ximalayaHealthy: xRem == 0,
                ximalayaCooldownRemainingSec: xRem,
                tingyouHealthy: tRem == 0,
                tingyouCooldownRemainingSec: tRem,
                lastSwitchReason: lastReason
            )
        }
    }
}

/// 播放源负载均衡与无感容灾路由决策器。
public final class PlaybackSourceRouter {
    public let tingyou: TingyouClient
    public let health: SourceHealthTracker

    public init(tingyou: TingyouClient = TingyouClient(), health: SourceHealthTracker = SourceHealthTracker()) {
        self.tingyou = tingyou
        self.health = health
    }

    public func resetConnections() {
        tingyou.resetConnections()
    }

    public func purgeCaches(keepingAlbumKey: String? = nil) {
        tingyou.purgeCaches(keepingAlbumKey: keepingAlbumKey)
    }

    /// 计算当前曲目的最优播放源尝试顺序。
    public func planRoutes(
        strategy: PlaybackSourceStrategy,
        signedIn: Bool,
        accountInCooldown: Bool,
        trackKnownPaid: Bool?,
        preferredProvider: AudioSourceProvider? = nil,
        excludedProviders: Set<AudioSourceProvider> = [],
        now: Date = Date()
    ) -> [AudioSourceProvider] {
        var order: [AudioSourceProvider]

        switch strategy {
        case .ximalayaOnly:
            order = [.ximalaya]

        case .tingyouFirst:
            if health.isHealthy(.tingyou, now: now) {
                order = accountInCooldown ? [.tingyou] : [.tingyou, .ximalaya]
            } else {
                order = accountInCooldown ? [.tingyou] : [.ximalaya, .tingyou]
            }

        case .auto:
            let xHealthy = health.isHealthy(.ximalaya, now: now) && !accountInCooldown
            let tHealthy = health.isHealthy(.tingyou, now: now)

            if accountInCooldown {
                // 账号风控冷却中：绝对避免继续撞喜马拉雅 VIP 付费授权接口
                if trackKnownPaid == false {
                    order = [.ximalaya, .tingyou]
                } else {
                    order = [.tingyou]
                }
            } else if !signedIn {
                // 未登录场景：已知付费曲目直连听友源，免费/未知曲目先试喜马匿名再无感切听友源
                if trackKnownPaid == true && tHealthy {
                    order = [.tingyou, .ximalaya]
                } else {
                    order = tHealthy ? [.ximalaya, .tingyou] : [.ximalaya]
                }
            } else if !xHealthy && tHealthy {
                // 主源熔断降级中：直接走听友源，降低切集等待延迟
                order = [.tingyou, .ximalaya]
            } else {
                // 默认健康主源优先，异常时无缝切听友备用源
                order = tHealthy ? [.ximalaya, .tingyou] : [.ximalaya]
            }
        }

        if let preferred = preferredProvider, strategy != .ximalayaOnly || preferred == .ximalaya {
            order.removeAll { $0 == preferred }
            order.insert(preferred, at: 0)
        }

        return order.filter { !excludedProviders.contains($0) }
    }

    /// 判断某次错误是否应当计入该播放源的健康熔断（区分“服务故障/风控”与“未登录/单集未收录”）。
    public static func healthImpact(
        for error: Error,
        provider: AudioSourceProvider,
        signedIn: Bool
    ) -> (shouldRecordFailure: Bool, immediateCooldownSeconds: TimeInterval?) {
        if error is CancellationError { return (false, nil) }
        if let urlErr = error as? URLError, urlErr.code == .cancelled { return (false, nil) }

        guard let xm = error as? XmlyError else {
            return (true, nil)
        }

        switch provider {
        case .ximalaya:
            switch xm.code {
            case "rate_limited":
                return (true, max(xm.retryAfter ?? 3600, 1800))
            case "login_required", "missing_account", "permission_denied", "preview_only", "quota_rejected":
                // 未登录或单曲无权限属于业务权限切换，不代表喜马拉雅服务不可用
                return (false, nil)
            case "insufficient_quota":
                return (signedIn, nil)
            case "network", "http_error", "invalid_media", "invalid_authorization", "invalid_quota", "response_too_large":
                return (true, nil)
            default:
                return (!xm.definitive, nil)
            }
        case .tingyou:
            switch xm.code {
            case "rate_limited":
                return (true, max(xm.retryAfter ?? 300, 300))
            case "tingyou_no_match", "tingyou_no_episode", "tingyou_not_found":
                // 某张专辑未收录不应触发听友源整体熔断
                return (false, nil)
            default:
                return (true, nil)
            }
        case .rss, .local:
            return (false, nil)
        }
    }

    public static func isFailoverEligibleError(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if let urlErr = error as? URLError, urlErr.code == .cancelled { return false }
        guard let xm = error as? XmlyError else { return true }
        switch xm.code {
        case "rate_limited",
             "insufficient_quota",
             "preview_only",
             "permission_denied",
             "quota_rejected",
             "login_required",
             "login_expired",
             "missing_account",
             "network",
             "http_error",
             "invalid_media",
             "invalid_authorization",
             "invalid_quota",
             "response_too_large":
            return true
        default:
            return !xm.definitive
        }
    }

    public static func failoverBannerMessage(from error: Error?, switchedTo: AudioSourceProvider) -> String {
        if switchedTo == .tingyou {
            if let xm = error as? XmlyError {
                switch xm.code {
                case "login_required", "login_expired", "missing_account":
                    return "未登录账号，已无缝切换至听友备用源播放"
                case "rate_limited":
                    return "账号风控冷却中，已无缝切换至听友备用源"
                case "insufficient_quota", "preview_only", "quota_rejected", "permission_denied":
                    return "主源受限，已无缝切换至听友备用源"
                default:
                    return "主源播放异常，已无缝切换至听友备用源"
                }
            }
            return "已无缝切换至听友备用源播放"
        }
        return "备用源异常，已自动切回喜马拉雅主源"
    }
}

/// 下一集提前预加载决策策略：兼顾秒切速度、低内存占用与喜马拉雅 VIP 防风控安全。
public enum PlaybackPreloadPolicy {
    /// 已预解析直链在内存中的最大有效时长（8 分钟，避开签名直链过期）。
    public static let resolvedCacheTtlSeconds: TimeInterval = 8 * 60
    /// 喜马拉雅 VIP 剧集仅在距离当前集有效播完（含跳过片尾）≤ 35 秒时才提前解析，避免快进/连跳制造多余 VIP 请求。
    public static let vipLeadWindowSeconds: Double = 35
    /// 喜马拉雅 VIP 剧集触发预加载前当前集至少已正常播放的秒数（短音频按 50% 折算）。
    public static let vipMinPlayedSeconds: Double = 15
    /// 听友源 / 免费源触发预加载前当前集稳定播放的最小秒数，兼顾手动点击「下一集」秒切体验。
    public static let nonVipMinPlayedSeconds: Double = 5
    /// 本地已下载文件触发预挂起缓冲的最小秒数。
    public static let localMinPlayedSeconds: Double = 2
    /// 后台播放仅在临近播完 ≤ 35 秒时保留预加载项，降低后台 Jetsam 内存压力。
    public static let backgroundWarmLeadSeconds: Double = 35

    public enum Decision: Equatable {
        case skip
        case resolveAndBuffer
    }

    public static func evaluate(
        enabled: Bool,
        isPlaying: Bool,
        isResolving: Bool,
        suspectedVoiceRiskControl: Bool,
        repeatOne: Bool,
        sleepRemainingTracks: Int,
        isInBackground: Bool,
        positionMs: Int64,
        durationMs: Int64,
        outroSkipMs: Int64,
        nextIsLocal: Bool,
        nextPrimaryRoute: AudioSourceProvider?,
        nextKnownPaid: Bool?,
        signedIn: Bool,
        accountInCooldown: Bool
    ) -> Decision {
        guard enabled,
              isPlaying,
              !isResolving,
              !suspectedVoiceRiskControl,
              !repeatOne,
              sleepRemainingTracks != 1 else {
            return .skip
        }

        let posSec = max(0, Double(positionMs) / 1000.0)
        let rawDurSec = max(0, Double(durationMs) / 1000.0)
        let clampedOutroSec = max(0, min(Double(outroSkipMs) / 1000.0, max(0, rawDurSec - 2.0)))
        let effectiveDurSec = max(0, rawDurSec - clampedOutroSec)
        let hasDuration = effectiveDurSec > 0
        let remainingSec = hasDuration ? max(0, effectiveDurSec - posSec) : .infinity

        let requiresXimalayaVip = !nextIsLocal
            && nextPrimaryRoute == .ximalaya
            && signedIn
            && !accountInCooldown
            && nextKnownPaid != false

        if requiresXimalayaVip {
            guard hasDuration, remainingSec <= vipLeadWindowSeconds else {
                return .skip
            }
            let playedEnough = (posSec >= vipMinPlayedSeconds)
                || (effectiveDurSec <= 40 && posSec >= effectiveDurSec * 0.5)
            return playedEnough ? .resolveAndBuffer : .skip
        }

        // 本地文件 / 听友源 / 喜马拉雅免费曲目：无 VIP 风控顾虑
        if isInBackground {
            guard hasDuration, remainingSec <= backgroundWarmLeadSeconds else {
                return .skip
            }
            return .resolveAndBuffer
        }

        let minPlayed = nextIsLocal ? localMinPlayedSeconds : nonVipMinPlayedSeconds
        if posSec >= minPlayed || (hasDuration && remainingSec <= vipLeadWindowSeconds) {
            return .resolveAndBuffer
        }
        return .skip
    }
}
