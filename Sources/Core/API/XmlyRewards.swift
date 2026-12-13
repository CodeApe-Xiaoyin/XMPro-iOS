import Foundation

public final class XmlyRewards {
    private static let path = "/lite-earn/ting/welfare"
    private static let salt = "0ab3443b71834b33be675af744d76ef0aaa74cd2b60c4b67"
    private static let fields = [
        "adId",
        "adResponseId",
        "isUnisdk",
        "ecpm",
        "verifyStr",
        "isSecondPhaseCompleted",
        "sourceName",
    ]
    /// 每日听时展示与领取的硬上限：1 天（24 小时 = 86400 秒），严禁超过 24 小时重复叠加。
    public static let maxDailyBalanceSeconds = XmlyIdentifiers.maxUsageSeconds
    /// 自动领取的低水位与目标水位：余额已有 4 小时以上时当天不再重复发起福利请求。
    public static let autoClaimLowWaterSeconds = 4 * 60 * 60
    public static let autoClaimTargetSeconds = 4 * 60 * 60
    /// 单轮自动领取最多提交次数，避免短时间高频连击触发风控。
    public static let maxAutoClaimsPerPass = 3
    /// 同一天内两次自动领取尝试的最小间隔（30 分钟）。
    public static let minSameDayAttemptIntervalMs: Int64 = 30 * 60 * 1000
    /// 过零点后等待的随机/固定缓冲秒数，避开 00:00:00 整点洪峰。
    public static let midnightJitterSeconds = 20

    private static let beijingTimeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!
    private static let uidRegex = try! NSRegularExpression(pattern: "^[1-9][0-9]*$")

    /// 按北京时间（UTC+8）返回日期键（如 "2026-12-12"），用于与喜马拉雅服务端 00:00 重置对齐。
    public static func beijingDayKey(ms: Int64) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = beijingTimeZone
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    /// 返回当前时间戳距离当日北京时间 00:00 已过去多少秒。
    public static func secondsPastBeijingMidnight(ms: Int64) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = beijingTimeZone
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let comps = cal.dateComponents([.hour, .minute, .second], from: date)
        return (comps.hour ?? 0) * 3600 + (comps.minute ?? 0) * 60 + (comps.second ?? 0)
    }

    /// 识别喜马拉雅服务端返回的风控/频繁操作文案，并估算建议冷却秒数。
    public static func rateLimitDelay(from message: String) -> TimeInterval? {
        let normalized = message.replacingOccurrences(of: " ", with: "")
        if normalized.contains("24小时") || normalized.contains("24h") || normalized.contains("一天后") {
            return 24 * 60 * 60
        }
        if normalized.contains("频繁") || normalized.contains("风控") || normalized.contains("受限") {
            return 60 * 60
        }
        return nil
    }

    /// 检测 VIP 音频流是否被官方替换为短语音限制提示（如“24小时内暂无法播放该声音，请明天再试”）。
    public static func isSuspectedVoiceRestriction(
        requiresReward: Bool,
        metadataDurationSec: Double,
        actualDurationMs: Int64
    ) -> Bool {
        requiresReward && metadataDurationSec >= 60 && actualDurationMs > 0 && actualDurationMs <= 25_000
    }

    private let client: XmlyClient
    public private(set) var lastError: String = ""

    public init(client: XmlyClient) {
        self.client = client
    }

    private func uid() throws -> String {
        guard let account = client.credentials else {
            throw XmlyError("login_expired", "领取或查询听时需要有效的登录态", definitive: true)
        }
        let range = NSRange(account.uid.startIndex..<account.uid.endIndex, in: account.uid)
        guard Self.uidRegex.firstMatch(in: account.uid, options: [], range: range) != nil else {
            throw XmlyError("auth_required", "登录态缺少有效账号标识", definitive: true)
        }
        return account.uid
    }

    private func result(_ response: [String: Any]) throws -> [String: Any] {
        guard let data = response["data"] as? [String: Any],
              let success = data["success"] as? Bool else {
            throw XmlyError("invalid_response", "福利响应缺少明确结果")
        }
        if !success {
            let candidates = [
                data["msg"] as? String,
                data["message"] as? String,
                response["msg"] as? String,
            ].compactMap { $0 }.first { !$0.isEmpty }
            let message = candidates ?? "福利请求未成功，请在官方 App 检查"
            if let delay = Self.rateLimitDelay(from: message) {
                throw XmlyError("rate_limited", message, retryAfter: delay, definitive: true)
            }
            throw XmlyError("reward_rejected", message, definitive: true)
        }
        return data
    }

    public func tasks() async throws -> [String: Any] {
        _ = try uid()
        let response = try await client.request(
            method: "GET",
            origin: XmlyClient.welfareOrigin,
            path: "\(Self.path)/queryVipDurationTask/ts-\(ServerClock.shared.now())"
        )
        return ["data": try result(response)]
    }

    public func claim(fields: [String: Any] = [:]) async throws -> [String: Any] {
        guard let account = client.credentials else {
            throw XmlyError("login_expired", "领取听时需要有效的登录态", definitive: true)
        }
        let owner = try uid()
        var payload = try normalize(fields)
        let requestId = UUID().uuidString.lowercased()
        let timestamp = ServerClock.shared.now()
        var parts = "\(requestId)&\(owner)&\(timestamp)"
        if let phase = payload["isSecondPhaseCompleted"] {
            parts += "&\(phase)"
        }
        payload["requestId"] = requestId
        payload["uid"] = Int64(owner) ?? 0
        payload["ts"] = timestamp
        payload["signature"] = XmlyCrypto.md5Hex(Data("\(parts)&\(Self.salt)".utf8))
        payload["ticket"] = XmlyCrypto.freshTicket(
            credentials: account,
            attributes: "b=lite&s=lite_time_reward&u=\(owner)"
        )
        let response = try await client.request(
            method: "POST",
            origin: XmlyClient.welfareOrigin,
            path: "\(Self.path)/rewardDuration/ts-\(timestamp)",
            json: payload,
            readOnly: false
        )
        return ["data": try result(response)]
    }

    static func runPass(
        isEnabled: () -> Bool,
        quota: () async throws -> Quota,
        submit: () async throws -> Void,
        targetSeconds: Int = autoClaimTargetSeconds,
        maxBalanceSeconds: Int = maxDailyBalanceSeconds,
        maxRounds: Int = maxAutoClaimsPerPass,
        onClaimSucceeded: (() -> Void)? = nil,
        sleepBetweenClaims: (() async -> Void)? = nil
    ) async throws -> Quota {
        var current = try await quota()
        let effectiveTarget = max(0, min(targetSeconds, maxBalanceSeconds))
        let rounds = max(0, maxRounds)
        for round in 0..<rounds {
            guard !Task.isCancelled, isEnabled() else { break }
            if current.remainingSeconds >= effectiveTarget || current.remainingSeconds >= maxBalanceSeconds {
                break
            }
            if round > 0 {
                if let sleepBetweenClaims {
                    await sleepBetweenClaims()
                } else {
                    let jitterMs = UInt64.random(in: 2500...4500)
                    try? await Task.sleep(nanoseconds: jitterMs * 1_000_000)
                }
                guard !Task.isCancelled, isEnabled() else { break }
            }
            let before = current.remainingSeconds
            try await submit()
            onClaimSucceeded?()
            current = try await quota()
            if current.remainingSeconds <= before { break }
        }
        return current
    }

    public func refresh(enabled: Bool, quota: () async throws -> Quota) async throws -> Quota {
        lastError = ""
        return try await Self.runPass(isEnabled: { enabled }, quota: quota) {
            do { _ = try await self.claim() }
            catch {
                self.lastError = error.localizedDescription
                throw error
            }
        }
    }

    public func tiersAndDiagnostics() async throws -> (tiers: [RewardTier], diagnostics: String) {
        let taskObj = try await tasks()
        let data = (taskObj["data"] as? [String: Any]) ?? [:]
        let list = (data["tierList"] as? [[String: Any]]) ?? []
        var result: [RewardTier] = []
        for (idx, row) in list.enumerated() {
            guard let seconds = (row["tierDuration"] as? NSNumber)?.intValue, seconds > 0 else { continue }
            let desc = (row["tierDurationDesc"] as? String) ?? ""
            result.append(RewardTier(
                index: (row["index"] as? NSNumber)?.intValue ?? idx,
                seconds: seconds,
                label: desc.isEmpty ? "\(seconds / 60) 分钟" : desc,
                status: (row["status"] as? NSNumber)?.intValue ?? -1,
                receiveTime: (row["receiveTime"] as? NSNumber)?.int64Value ?? 0
            ))
        }
        let sortedTiers = result.sorted { $0.seconds < $1.seconds }
        let scrubbed = scrub(data)
        let diag: String
        if let jsonData = try? JSONSerialization.data(withJSONObject: scrubbed, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: jsonData, encoding: .utf8) {
            diag = str
        } else {
            diag = "{}"
        }
        return (sortedTiers, diag)
    }

    public func tiers() async throws -> [RewardTier] {
        try await tiersAndDiagnostics().tiers
    }

    public func taskDiagnostics() async throws -> String {
        try await tiersAndDiagnostics().diagnostics
    }

    private func scrub(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict {
                let lower = k.lowercased()
                if lower.contains("ticket") || lower.contains("token") || lower.contains("verifystr") || k == "signature" {
                    out[k] = "***"
                } else {
                    out[k] = scrub(v)
                }
            }
            return out
        } else if let arr = value as? [Any] {
            return arr.map { scrub($0) }
        }
        return value
    }

    private func normalize(_ fields: [String: Any]) throws -> [String: Any] {
        var payload: [String: Any] = [:]
        for key in Self.fields {
            guard let value = fields[key] else { continue }
            if key != "sourceName" && value is NSNull { continue }
            if key == "verifyStr" {
                if value is NSNull { continue }
                if let s = value as? String, s.isEmpty { continue }
                if let b = value as? Bool, !b { continue }
            }
            if let s = value as? String, s.count > 8192 {
                throw XmlyError("invalid_reward", "福利请求字段过长", definitive: true)
            }
            if let d = value as? Double, !d.isFinite {
                throw XmlyError("invalid_reward", "福利请求字段格式无效", definitive: true)
            }
            payload[key] = value
        }
        return payload
    }
}
