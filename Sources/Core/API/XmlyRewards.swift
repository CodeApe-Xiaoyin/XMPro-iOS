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
    private static let maxClaims = 64
    private static let uidRegex = try! NSRegularExpression(pattern: "^[1-9][0-9]*$")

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
            throw XmlyError("reward_rejected", candidates ?? "福利请求未成功，请在官方 App 检查", definitive: true)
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

    public func refresh(enabled: Bool, quota: () async throws -> Quota) async throws -> Quota {
        var current = try await quota()
        lastError = ""
        if !enabled { return current }
        for _ in 0..<Self.maxClaims {
            let before = current.remainingSeconds
            do {
                _ = try await claim()
                current = try await quota()
            } catch let error as XmlyError {
                lastError = error.message
                break
            } catch {
                lastError = "领取听时未完成，请在官方 App 核对"
                break
            }
            if current.remainingSeconds <= before { break }
        }
        return current
    }

    public func tiers() async throws -> [RewardTier] {
        let taskObj = try await tasks()
        guard let data = taskObj["data"] as? [String: Any],
              let list = data["tierList"] as? [[String: Any]] else {
            return []
        }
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
        return result.sorted { $0.seconds < $1.seconds }
    }

    public func taskDiagnostics() async throws -> String {
        let taskObj = try await tasks()
        let data = (taskObj["data"] as? [String: Any]) ?? [:]
        let scrubbed = scrub(data)
        if let jsonData = try? JSONSerialization.data(withJSONObject: scrubbed, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: jsonData, encoding: .utf8) {
            return str
        }
        return "{}"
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
