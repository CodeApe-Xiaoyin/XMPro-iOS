import Foundation
import Security

public actor XmlyLogin {
    public static let captchaId = "3723312ce42a04b5c0b40e605a882037"
    public static let passport = "https://passport.ximalaya.com"
    public static let fields = ["captcha_id", "lot_number", "pass_token", "gen_time", "captcha_output"]
    private static let maxBytes = 512 * 1024
    private static let salt = "MOBILE-V1-PRODUCT-7D74899B338B4F348E2383970CC09991E8E8D8F2BC744EF0BEE94D76D718C089"
    private static let modulusHex =
        "9585a4773abeecb949701d49762f2dfab9599ba19dfe1e1a2fa200e32e0444f426da528912" +
        "d9ea8669515f6f1014c454e1343b97abf7c10fe49d520a6999c66b230e0730c3f8" +
        "02d136a892501ff2b13d699b5c7ecbbfef428ac36d3d83a5bd627f18746a7fdc77" +
        "4c12a38de2760a3b95c653c10d7eb7f84722976251f649556b"

    private static let mobileRegex = try! NSRegularExpression(pattern: "^\\+?[0-9]{6,18}$")
    private static let printableRegex = try! NSRegularExpression(pattern: "^[\\x21-\\x7e]{1,8192}$")
    private static let challengeRegex = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{1,128}$")
    private static let codeRegex = try! NSRegularExpression(pattern: "^[0-9]{4,8}$")
    private static let uidRegex = try! NSRegularExpression(pattern: "^[1-9][0-9]{0,19}$")
    private static let tokenRegex = try! NSRegularExpression(pattern: "^[A-Za-z0-9._~+/=\\-]{1,8192}$")
    private static let retRegex = try! NSRegularExpression(pattern: "^-?[0-9]{1,9}$")

    private struct Pending {
        let id: String
        let encryptedMobile: String
        let deviceId: String
        let expiresAt: Int64
        var attempts: Int = 0
    }

    private let deviceId: String
    private let session: URLSession
    private var lastSms: [String: Int64] = [:]
    private var usedLots: [String: Int64] = [:]
    private var pending: Pending?
    private var generation = 0

    public init(deviceOverride: String? = nil) {
        if let override = deviceOverride, !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.deviceId = override
        } else {
            self.deviceId = XmlyCrypto.randomUUIDv4()
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": XmlyUserAgent.nativeAPI]
        self.session = URLSession(configuration: config)
    }

    public func clear() {
        generation += 1
        pending = nil
    }

    public func sendSms(mobile: String, geetest: [String: String], device: String = "") async throws -> String {
        guard Self.matches(Self.mobileRegex, mobile) else {
            throw XmlyError("invalid_mobile", "手机号格式无效", definitive: true)
        }
        for key in Self.fields {
            guard let val = geetest[key], Self.matches(Self.printableRegex, val) else {
                throw XmlyError("invalid_captcha", "安全验证字段无效", definitive: true)
            }
        }
        guard geetest["captcha_id"]?.lowercased() == Self.captchaId.lowercased() else {
            throw XmlyError("invalid_captcha", "安全验证字段无效", definitive: true)
        }
        if device.count > 128 || device.unicodeScalars.contains(where: { $0.value <= 32 || $0.value >= 127 || ";&,\\\"".unicodeScalars.contains($0) }) {
            throw XmlyError("invalid_device", "登录设备标识无效", definitive: true)
        }

        let lot = XmlyCrypto.sha256Hex(geetest["lot_number"]!)
        let cleanMobile = mobile.hasPrefix("+") ? String(mobile.dropFirst()) : mobile
        let phoneHash = XmlyCrypto.sha256Hex(cleanMobile)

        let now = ServerClock.shared.now()
        usedLots = usedLots.filter { now - $0.value < 600_000 }
        lastSms = lastSms.filter { now - $0.value < 180_000 }

        if let seen = usedLots[lot], now - seen < 600_000 {
            throw XmlyError("captcha_reused", "本次安全验证已使用，请重新验证", definitive: true)
        }
        if let last = lastSms[phoneHash], now - last < 180_000 {
            let waitSec = ((180_000 - (now - last)) + 999) / 1000
            throw XmlyError("sms_cooldown", "请在 \(waitSec) 秒后重新发送短信", definitive: true)
        }
        pending = nil
        let currentGen = generation
        let target = device.isEmpty ? deviceId : device
        let encrypted = try Self.encryptMobile(mobile)
        let nonceVal = try await fetchNonce(device: target)
        if currentGen != generation {
            throw XmlyError("challenge_invalid", "短信验证已取消", definitive: true)
        }

        var fdsDict: [String: String] = [:]
        for key in Self.fields {
            fdsDict[key] = geetest[key]!
        }
        let fdsData = try JSONSerialization.data(withJSONObject: fdsDict, options: [])
        let fdsJson = String(data: fdsData, encoding: .utf8) ?? "{}"

        let values: [String: String] = [
            "mobile": encrypted,
            "sendType": "1",
            "biz": "1",
            "nonce": nonceVal,
            "fdsOtp": fdsJson,
        ]
        usedLots[lot] = ServerClock.shared.now()
        _ = try await post(path: "mobile/sms/v3/send", device: target, values: values, operation: "sms_send")
        let sentAt = ServerClock.shared.now()
        lastSms[phoneHash] = sentAt
        if currentGen != generation {
            throw XmlyError("challenge_invalid", "短信验证已取消", definitive: true)
        }
        var randBytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, 32, &randBytes)
        let id = XmlyCrypto.base64UrlNoPad(Data(randBytes))
        pending = Pending(id: id, encryptedMobile: encrypted, deviceId: target, expiresAt: sentAt + 600_000)
        return id
    }

    public func verifySms(challengeId: String, code: String) async throws -> LoginResult {
        guard Self.matches(Self.challengeRegex, challengeId) else {
            throw XmlyError("challenge_invalid", "需要有效的短信验证请求", definitive: true)
        }
        guard Self.matches(Self.codeRegex, code) else {
            throw XmlyError("invalid_code", "短信验证码必须为 4 至 8 位数字", definitive: true)
        }
        guard var active = pending, active.id == challengeId else {
            throw XmlyError("challenge_invalid", "短信验证不存在或已完成", definitive: true)
        }
        try checkActive(active)
        active.attempts += 1
        pending = active
        defer {
            if let cur = pending, cur.id == active.id, cur.attempts >= 5 {
                pending = nil
            }
        }

        let nonceVal = try await fetchNonce(device: active.deviceId)
        try checkActive(active)
        let verifyRes = try await post(
            path: "mobile/sms/v2/verify",
            device: active.deviceId,
            values: [
                "mobile": active.encryptedMobile,
                "code": code,
                "nonce": nonceVal,
            ],
            operation: "sms_verify"
        )
        let smsKey: String
        if let primary = verifyRes["bizKey"] as? String, !primary.isEmpty {
            smsKey = primary
        } else if let secondary = verifyRes["smsKey"] as? String, !secondary.isEmpty {
            smsKey = secondary
        } else {
            throw XmlyError("invalid_response", "登录响应缺少有效短信密钥")
        }
        if smsKey.count > 8192 {
            throw XmlyError("invalid_response", "登录响应缺少有效短信密钥")
        }

        try checkActive(active)
        let loginNonce = try await fetchNonce(device: active.deviceId)
        try checkActive(active)
        let login = try await post(
            path: "mobile/login/quick/v2",
            device: active.deviceId,
            values: [
                "mobile": active.encryptedMobile,
                "smsKey": smsKey,
                "nonce": loginNonce,
            ],
            operation: "quick_login"
        )
        try checkActive(active)

        let nested = login["data"] as? [String: Any]
        let rawUid = Self.nonEmptyValue(login["uid"]) ?? Self.nonEmptyValue(nested?["uid"])
        let rawToken = Self.nonEmptyValue(login["token"]) ?? Self.nonEmptyValue(nested?["token"])
        let uidStr = rawUid.map { "\($0)" }
        let tokenStr = rawToken as? String
        guard let uid = uidStr, Self.matches(Self.uidRegex, uid),
              let token = tokenStr, Self.matches(Self.tokenRegex, token) else {
            throw XmlyError("invalid_response", "登录响应缺少有效账号凭据")
        }
        pending = nil

        func field(_ keys: Set<String>) -> String {
            Self.findString(in: login, keys: keys) ?? ""
        }
        let creds = try Credentials(rawToken: "\(uid)&\(token)", rawDeviceId: active.deviceId)
        let avatar = field(["avatar", "avatarUrl", "logoPic", "smallLogo"])
        return LoginResult(
            credentials: creds,
            nickname: field(["nickname", "userName", "nickName"]),
            avatarUrl: avatar.isEmpty ? nil : avatar,
            mobile: field(["mobile", "phone", "mobilePhone"])
        )
    }

    private func checkActive(_ value: Pending) throws {
        guard let cur = pending, cur.id == value.id else {
            throw XmlyError("challenge_invalid", "短信验证已取消或被替换", definitive: true)
        }
        if ServerClock.shared.now() >= value.expiresAt {
            pending = nil
            throw XmlyError("challenge_expired", "短信验证已过期，请重新发送", definitive: true)
        }
    }

    private func fetchNonce(device: String) async throws -> String {
        let result = try await request(method: "GET", path: "mobile/nonce/\(ServerClock.shared.now())", device: device, body: nil)
        if result["ret"] != nil {
            try Self.check(result, operation: "nonce")
        }
        guard let nonce = result["nonce"] as? String, !nonce.isEmpty, nonce.count <= 1024 else {
            throw XmlyError("invalid_response", "登录响应缺少有效 nonce")
        }
        return nonce
    }

    private func post(path: String, device: String, values: [String: String], operation: String) async throws -> [String: Any] {
        var payload: [String: Any] = values
        payload["signature"] = Self.signature(values)
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        let body = String(data: data, encoding: .utf8) ?? "{}"
        let result = try await request(method: "POST", path: path, device: device, body: body)
        try Self.check(result, operation: operation)
        return result
    }

    private func request(method: String, path: String, device: String, body: String?) async throws -> [String: Any] {
        guard let url = URL(string: "\(Self.passport)/\(path)") else {
            throw XmlyError("invalid_url", "登录地址无效", definitive: true)
        }
        let cookie = XmlyUserAgent.passportIOSCookie(deviceId: device)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(XmlyUserAgent.nativeAPI, forHTTPHeaderField: "User-Agent")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue("$version=1", forHTTPHeaderField: "Cookie2")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(body.utf8)
        }

        let attemptCount = (method == "GET") ? 4 : 1
        var lastError: Error?
        for attempt in 0..<attemptCount {
            try Task.checkCancellation()
            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    throw XmlyError("network_error", "登录连接失败或超时，请勿自动重发短信")
                }
                ServerClock.shared.observeDateHeader(http.value(forHTTPHeaderField: "Date"))
                if data.count > Self.maxBytes {
                    throw XmlyError("response_too_large", "登录响应超出大小限制")
                }
                if http.statusCode != 200 {
                    throw XmlyError(
                        "http_error",
                        "登录服务请求失败（HTTP \(http.statusCode)）",
                        definitive: (400...499).contains(http.statusCode) && http.statusCode != 429
                    )
                }
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw XmlyError("invalid_response", "登录响应格式无效")
                }
                ServerClock.shared.observePayload(json)
                return json
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlError as URLError where urlError.code == .cancelled {
                throw CancellationError()
            } catch let err as XmlyError {
                if err.code != "http_error" || err.definitive || attempt == attemptCount - 1 {
                    throw err
                }
                lastError = err
            } catch {
                if Task.isCancelled { throw CancellationError() }
                if method != "GET" || attempt == attemptCount - 1 {
                    throw XmlyError("network_error", "登录连接失败或超时，请勿自动重发短信")
                }
                lastError = error
            }
            try await Task.sleep(nanoseconds: UInt64(500_000_000) << attempt)
        }
        throw XmlyError("network_error", lastError?.localizedDescription ?? "登录连接失败或超时，请勿自动重发短信")
    }

    private static func check(_ result: [String: Any], operation: String) throws {
        guard let rawRet = result["ret"] else {
            throw XmlyError("invalid_response", "登录响应状态无效")
        }
        let ret = "\(rawRet)"
        guard matches(retRegex, ret) else {
            throw XmlyError("invalid_response", "登录响应状态无效")
        }
        if ret != "0" {
            let serverMsg = [result["msg"] as? String, result["message"] as? String]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let detail = serverMsg.map { "：\($0)" } ?? "，请重新验证"
            throw XmlyError("\(operation)_rejected", "登录请求未成功（错误码 \(ret)）\(detail)", definitive: true)
        }
    }

    public static func signature(_ values: [String: String]) -> String {
        var canonical = ""
        for key in values.keys.sorted() {
            canonical += "\(key)=\(values[key] ?? "")&"
        }
        let upper = canonical.uppercased() + salt
        return XmlyCrypto.sha1Hex(Data(upper.utf8))
    }

    public static func encryptMobile(_ mobile: String) throws -> String {
        let modBytes = XmlyCrypto.hexToData(modulusHex)
        // ASN.1 DER PKCS#1 RSAPublicKey:
        // SEQUENCE (0x30 0x81 0x8A) {
        //   INTEGER (0x02 0x81 0x81 0x00 <128-byte modulus>)
        //   INTEGER (0x02 0x03 0x01 0x00 0x01) // 65537
        // }
        var der = Data()
        // 3 bytes (02 81 81) + 129 bytes (00 + 128-byte modulus) + 5 bytes (02 03 01 00 01) = 137 = 0x89
        der.append(contentsOf: [0x30, 0x81, 0x89])
        der.append(contentsOf: [0x02, 0x81, 0x81, 0x00])
        der.append(modBytes)
        der.append(contentsOf: [0x02, 0x03, 0x01, 0x00, 0x01])

        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 1024,
        ]
        var cfError: Unmanaged<CFError>?
        guard let secKey = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &cfError) else {
            throw XmlyError("crypto_error", "无法初始化登录加密公钥")
        }
        let message = Data(mobile.utf8)
        guard let cipherData = SecKeyCreateEncryptedData(secKey, .rsaEncryptionPKCS1, message as CFData, &cfError) as Data? else {
            throw XmlyError("crypto_error", "手机号加密失败")
        }
        return cipherData.base64EncodedString()
    }

    private static func matches(_ regex: NSRegularExpression, _ value: String) -> Bool {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range) != nil
    }

    private static func nonEmptyValue(_ raw: Any?) -> Any? {
        guard let raw, !(raw is NSNull) else { return nil }
        if let s = raw as? String, s.isEmpty { return nil }
        if let b = raw as? Bool, !b { return nil }
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? n : nil
            }
            if n.int64Value == 0 { return nil }
        }
        return raw
    }

    private static func findString(in root: [String: Any], keys: Set<String>) -> String? {
        var queue: [Any] = [root]
        var idx = 0
        var visited = 0
        while idx < queue.count && visited < 2000 {
            let node = queue[idx]
            idx += 1
            visited += 1
            if let dict = node as? [String: Any] {
                for (k, v) in dict where keys.contains(k) {
                    if let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return s
                    }
                }
                for v in dict.values {
                    if v is [String: Any] || v is [Any] {
                        queue.append(v)
                    }
                }
            } else if let arr = node as? [Any] {
                for child in arr {
                    if child is [String: Any] || child is [Any] {
                        queue.append(child)
                    }
                }
            }
        }
        return nil
    }
}
