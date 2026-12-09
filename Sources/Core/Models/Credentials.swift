import CryptoKit
import Foundation

public struct Credentials: CustomStringConvertible, Equatable {
    public let token: String
    public let deviceId: String

    private static let tokenRegex = try! NSRegularExpression(pattern: "^[1-9][0-9]{0,19}&[A-Za-z0-9._~+/=\\-]{1,8192}$")
    private static let deviceRegex = try! NSRegularExpression(pattern: "^[A-Za-z0-9_.:\\-]{1,128}$")
    private static let cookiePairRegex = try! NSRegularExpression(pattern: #"(?:^|[;:\s"'`])1&_(token|device)\s*=\s*([^;\s"'`\\,]+)"#)

    public init(rawToken: String, rawDeviceId: String) throws {
        var trimmedToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedToken.hasPrefix("1&_token=") {
            trimmedToken = String(trimmedToken.dropFirst("1&_token=".count))
        }
        let trimmedDevice = rawDeviceId.trimmingCharacters(in: .whitespacesAndNewlines)

        let tokenRange = NSRange(trimmedToken.startIndex..<trimmedToken.endIndex, in: trimmedToken)
        guard Self.tokenRegex.firstMatch(in: trimmedToken, options: [], range: tokenRange) != nil else {
            throw XmlyError("invalid_credentials", "账号凭据必须是数字 UID 与登录令牌", definitive: true)
        }
        let deviceRange = NSRange(trimmedDevice.startIndex..<trimmedDevice.endIndex, in: trimmedDevice)
        guard Self.deviceRegex.firstMatch(in: trimmedDevice, options: [], range: deviceRange) != nil else {
            throw XmlyError("invalid_credentials", "请填写原设备 ID", definitive: true)
        }
        self.token = trimmedToken
        self.deviceId = trimmedDevice
    }

    public var uid: String {
        String(token.prefix { $0 != "&" })
    }

    public var identity: String {
        Self.sha256Hex("\(uid)|\(deviceId)")
    }

    public var cacheIdentity: String {
        Self.sha256Hex("\(token)|android&\(deviceId)&3.4.10")
    }

    public var cookie: String {
        "1&_token=\(token); 1&_device=android&\(deviceId)&3.4.10; channel=and-f5; impl=com.ximalaya.ting.lite; appid=1463"
    }

    public func toDictionary() -> [String: String] {
        ["token": token, "device_id": deviceId]
    }

    public var description: String { "Credentials(redacted)" }

    public static func parse(_ input: String) throws -> Credentials {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") {
            guard let data = text.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw XmlyError("invalid_credentials", "登录信息 JSON 格式错误", definitive: true)
            }
            return try parse(dictionary: obj)
        } else {
            return try parse(dictionary: ["cookie": text])
        }
    }

    public static func parse(dictionary source: [String: Any]) throws -> Credentials {
        var map = source
        if let xmly = map["xmly"] as? [String: Any] { map = xmly }
        if let config = map["config"] as? [String: Any] { map = config }
        let headers = (map["headers"] as? [String: Any]) ?? [:]
        let cookie = headers["cookie"] ?? headers["Cookie"] ?? map["cookie"]
        var token = map["token"] as? String
        var device = (map["device_id"] ?? map["deviceId"]) as? String

        if let cookieStr = cookie as? String {
            var parts: [String: String] = [:]
            let range = NSRange(cookieStr.startIndex..<cookieStr.endIndex, in: cookieStr)
            let matches = cookiePairRegex.matches(in: cookieStr, options: [], range: range)
            for match in matches {
                guard let keyRange = Range(match.range(at: 1), in: cookieStr),
                      let valRange = Range(match.range(at: 2), in: cookieStr) else { continue }
                let key = "1&_" + String(cookieStr[keyRange])
                let val = String(cookieStr[valRange])
                if let existing = parts[key], existing != val {
                    throw XmlyError(
                        "invalid_credentials",
                        "包含多组登录信息，请只保留一个账号的 Cookie",
                        definitive: true
                    )
                }
                parts[key] = val
            }
            if token == nil { token = parts["1&_token"] }
            if let deviceCookie = parts["1&_device"] {
                let fields = deviceCookie.split(separator: "&", omittingEmptySubsequences: false)
                if fields.count > 1, device == nil {
                    device = String(fields[1])
                }
            }
        }

        guard let finalToken = token, let finalDevice = device else {
            throw XmlyError("invalid_credentials", "缺少账号令牌或原设备 ID", definitive: true)
        }
        return try Credentials(rawToken: finalToken, rawDeviceId: finalDevice)
    }

    public static func fromDictionary(_ map: [String: Any]) throws -> Credentials {
        guard let token = map["token"] as? String,
              let device = (map["device_id"] ?? map["deviceId"]) as? String else {
            throw XmlyError("invalid_credentials", "登录信息缺少令牌或设备 ID", definitive: true)
        }
        return try Credentials(rawToken: token, rawDeviceId: device)
    }

    public static func sha256Hex(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
