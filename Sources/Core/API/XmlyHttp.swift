import Foundation

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public final class XmlyHttp {
    public static let searchOrigin = "https://www.ximalaya.com"
    public static let maxResponseBytes = 2 * 1024 * 1024
    private static let maxAttempts = 3

    private let redirectDelegate = NoRedirectDelegate()
    private var session: URLSession
    private let searchOrigin: String
    private let lock = NSLock()
    private var cooldowns: [String: Date] = [:]

    private struct RetryableError: Error {}

    private struct Outcome {
        let status: Int
        let body: String
        let url: String
        let retryAfter: String?
    }

    public init(searchOrigin: String = XmlyHttp.searchOrigin) {
        self.searchOrigin = searchOrigin
        self.session = Self.makeSession(delegate: redirectDelegate)
    }

    private static func makeSession(delegate: URLSessionTaskDelegate) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["User-Agent": XmlyUserAgent.nativeAPI]
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    public func resetConnections() {
        lock.lock()
        let old = session
        session = Self.makeSession(delegate: redirectDelegate)
        lock.unlock()
        old.finishTasksAndInvalidate()
    }

    private func activeSession() -> URLSession {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    public func get(
        origin: String,
        path: String,
        query: [String: String] = [:],
        credentials: Credentials? = nil,
        signed: Bool = false,
        readOnly: Bool = true,
        headers: [String: String] = [:],
        responseLimit: Int = XmlyHttp.maxResponseBytes
    ) async throws -> [String: Any] {
        try await execute(
            method: "GET",
            origin: origin,
            path: path,
            query: query,
            body: nil,
            form: false,
            credentials: credentials,
            signed: signed,
            readOnly: readOnly,
            responseLimit: responseLimit,
            headers: headers
        )
    }

    public func postJson(
        origin: String,
        path: String,
        query: [String: String] = [:],
        json: [String: Any] = [:],
        credentials: Credentials? = nil,
        signed: Bool = false,
        readOnly: Bool = true,
        responseLimit: Int = XmlyHttp.maxResponseBytes,
        headers: [String: String] = [:]
    ) async throws -> [String: Any] {
        guard JSONSerialization.isValidJSONObject(json) else {
            throw XmlyError("invalid_request", "请求参数包含无法序列化的无效数值", definitive: true)
        }
        let data = try JSONSerialization.data(withJSONObject: json, options: [])
        let body = String(data: data, encoding: .utf8) ?? "{}"
        return try await execute(
            method: "POST",
            origin: origin,
            path: path,
            query: query,
            body: body,
            form: false,
            credentials: credentials,
            signed: signed,
            readOnly: readOnly,
            responseLimit: responseLimit,
            headers: headers
        )
    }

    public func postForm(
        origin: String,
        path: String,
        query: [String: String] = [:],
        form: [String: String],
        credentials: Credentials? = nil,
        signed: Bool = false,
        readOnly: Bool = true,
        responseLimit: Int = XmlyHttp.maxResponseBytes,
        headers: [String: String] = [:]
    ) async throws -> [String: Any] {
        let body = form.map { key, value in
            "\(Self.formEncode(key))=\(Self.formEncode(value))"
        }.joined(separator: "&")
        return try await execute(
            method: "POST",
            origin: origin,
            path: path,
            query: query,
            body: body,
            form: true,
            credentials: credentials,
            signed: signed,
            readOnly: readOnly,
            responseLimit: responseLimit,
            headers: headers
        )
    }

    public func followRedirect(_ urlString: String) async -> String {
        var current = urlString
        let currentSession = activeSession()
        for _ in 0..<4 {
            if Task.isCancelled { return current }
            guard let url = URL(string: current) else { return current }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            req.setValue("*/*", forHTTPHeaderField: "Accept")
            req.setValue(XmlyUserAgent.mediaStream, forHTTPHeaderField: "User-Agent")
            do {
                let (_, response) = try await currentSession.data(for: req)
                guard let http = response as? HTTPURLResponse,
                      (300...399).contains(http.statusCode),
                      let location = http.value(forHTTPHeaderField: "Location")?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !location.isEmpty else {
                    return current
                }
                guard let resolved = URL(string: location, relativeTo: url)?.absoluteURL.absoluteString,
                      let safe = try? XmlyIdentifiers.mediaUri(resolved) else {
                    return current
                }
                current = safe
            } catch {
                return current
            }
        }
        return current
    }

    private func execute(
        method: String,
        origin: String,
        path: String,
        query: [String: String],
        body: String?,
        form: Bool,
        credentials: Credentials?,
        signed: Bool,
        readOnly: Bool,
        responseLimit: Int,
        headers: [String: String]
    ) async throws -> [String: Any] {
        if signed && credentials == nil {
            throw XmlyError("login_required", "签名请求需要登录", definitive: true)
        }
        for attempt in 0..<Self.maxAttempts {
            try Task.checkCancellation()
            try await awaitCooldown(origin: origin)
            do {
                let outcome = try await send(
                    method: method,
                    origin: origin,
                    path: path,
                    query: query,
                    body: body,
                    form: form,
                    credentials: credentials,
                    signed: signed,
                    responseLimit: responseLimit,
                    headers: headers
                )
                return try interpret(
                    outcome: outcome,
                    origin: origin,
                    authenticated: credentials != nullValue,
                    retryAfterHeader: Self.parseRetryAfter(outcome.retryAfter),
                    readOnly: readOnly
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlError as URLError where urlError.code == .cancelled {
                throw CancellationError()
            } catch is RetryableError {
                if !readOnly || attempt == Self.maxAttempts - 1 {
                    throw XmlyError(
                        readOnly ? "network" : "uncertain",
                        readOnly ? "喜马拉雅服务暂时不可用" : "请求结果未知，请核对后重试"
                    )
                }
            } catch let error as XmlyError {
                throw error
            } catch {
                if Task.isCancelled { throw CancellationError() }
                resetConnections()
                if !readOnly || attempt == Self.maxAttempts - 1 {
                    throw XmlyError(
                        readOnly ? "network" : "uncertain",
                        readOnly ? "网络连接超时或中断，请重试" : "请求结果未知，请核对后重试"
                    )
                }
            }
            let delayNs: UInt64 = attempt == 0 ? 500_000_000 : 1_500_000_000
            try await Task.sleep(nanoseconds: delayNs)
        }
        throw XmlyError("network", "请求失败")
    }

    private var nullValue: Credentials? { nil }

    private func send(
        method: String,
        origin: String,
        path: String,
        query: [String: String],
        body: String?,
        form: Bool,
        credentials: Credentials?,
        signed: Bool,
        responseLimit: Int,
        headers: [String: String]
    ) async throws -> Outcome {
        guard var components = URLComponents(string: origin + path) else {
            throw XmlyError("invalid_url", "请求地址无效", definitive: true)
        }
        if !query.isEmpty {
            var items = components.queryItems ?? []
            for k in query.keys.sorted() {
                items.append(URLQueryItem(name: k, value: query[k]))
            }
            components.queryItems = items
        }
        guard let url = components.url else {
            throw XmlyError("invalid_url", "请求地址无效", definitive: true)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("close", forHTTPHeaderField: "Connection")
        let hasCustomUA = headers.keys.contains { $0.caseInsensitiveCompare("User-Agent") == .orderedSame }
        if !hasCustomUA {
            let defaultUA = (origin == searchOrigin) ? XmlyUserAgent.mobileWeb : XmlyUserAgent.nativeAPI
            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
        }
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let cred = credentials {
            req.setValue(cred.cookie, forHTTPHeaderField: "Cookie")
        }
        if signed {
            guard let cred = credentials else {
                throw XmlyError("login_required", "签名请求需要登录", definitive: true)
            }
            req.setValue(XmlyCrypto.freshTicket(credentials: cred), forHTTPHeaderField: "x-tk")
        }
        if let body {
            let contentType = form ? "application/x-www-form-urlencoded; charset=utf-8" : "application/json; charset=utf-8"
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(body.utf8)
        }

        let (data, response) = try await activeSession().data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw XmlyError("network", "无效的网络响应")
        }
        if data.count > responseLimit {
            throw XmlyError("response_too_large", "响应超过 \(responseLimit / (1024 * 1024)) MiB 上限")
        }
        ServerClock.shared.observeDateHeader(http.value(forHTTPHeaderField: "Date"))
        let text = String(data: data, encoding: .utf8) ?? ""
        return Outcome(
            status: http.statusCode,
            body: text,
            url: url.absoluteString,
            retryAfter: http.value(forHTTPHeaderField: "Retry-After")
        )
    }

    private func interpret(
        outcome: Outcome,
        origin: String,
        authenticated: Bool,
        retryAfterHeader: TimeInterval?,
        readOnly: Bool
    ) throws -> [String: Any] {
        let status = outcome.status
        if status == 429 {
            let wait = min(retryAfterHeader ?? 15, 30)
            lock.lock()
            cooldowns[origin] = Date().addingTimeInterval(wait)
            lock.unlock()
            throw XmlyError("rate_limited", "请求过于频繁，请稍后重试", retryAfter: retryAfterHeader ?? wait, definitive: true)
        }
        if status == 401 || (status == 403 && authenticated) {
            throw XmlyError("login_expired", "登录信息已失效，请重新登录", definitive: true)
        }
        if (500...599).contains(status) {
            throw RetryableError()
        }
        if status != 200 {
            let clientError = (400...499).contains(status)
            throw XmlyError(clientError ? "rejected" : "protocol", "接口返回 HTTP \(status)", definitive: clientError)
        }
        if outcome.body.isEmpty {
            throw XmlyError("invalid_json", "接口响应为空")
        }
        guard let data = outcome.body.data(using: .utf8),
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XmlyError("invalid_json", "接口返回无效 JSON")
        }
        ServerClock.shared.observePayload(payload)
        let expected = (origin == searchOrigin) ? "200" : "0"
        let code: String
        if let rawRet = payload["ret"] {
            if rawRet is NSNull {
                code = "0"
            } else {
                code = "\(rawRet)"
            }
        } else {
            code = "0"
        }
        if code != expected {
            let serverMsg = [
                payload["msg"] as? String,
                payload["message"] as? String,
                (payload["data"] as? [String: Any])?["msg"] as? String,
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            if let serverMsg, let delay = XmlyRewards.rateLimitDelay(from: serverMsg) {
                lock.lock()
                cooldowns[origin] = Date().addingTimeInterval(min(delay, 30))
                lock.unlock()
                throw XmlyError("rate_limited", serverMsg, retryAfter: delay, definitive: true)
            }
            if code == "429" {
                lock.lock()
                cooldowns[origin] = Date().addingTimeInterval(30)
                lock.unlock()
                throw XmlyError("rate_limited", serverMsg ?? "请求过于频繁，请稍后重试", retryAfter: 30, definitive: true)
            }
            if code == "401" {
                throw XmlyError("login_expired", "登录信息已失效，请重新登录", definitive: true)
            }
            if ["5", "403", "726"].contains(code) {
                throw XmlyError("permission_denied", serverMsg ?? "未获得本次请求的完整权限，请检查账号、听时和版权限制", definitive: true)
            }
            if code == "4" || code == "-4" {
                let detail = serverMsg.map { "：\($0)" } ?? "：听时额度或设备状态异常，请到官方 App 核对后再试"
                throw XmlyError("quota_rejected", "喜马拉雅拒绝了请求（ret=\(code)）\(detail)", definitive: true)
            }
            if code == "-400" {
                throw XmlyError("bad_timestamp", "请求校验失败（设备时间与服务端偏差过大），请校准时间后重试", definitive: true)
            }
            if code == "-1" {
                if readOnly { throw RetryableError() }
                throw XmlyError("uncertain", "请求结果未知，请核对后重试")
            }
            throw XmlyError("rejected", serverMsg ?? "喜马拉雅拒绝了请求（ret=\(code)）", definitive: true)
        }
        return payload
    }

    private func getCooldown(origin: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return cooldowns[origin]
    }

    private func clearCooldown(origin: String, matching until: Date) {
        lock.lock()
        defer { lock.unlock() }
        if cooldowns[origin] == until {
            cooldowns.removeValue(forKey: origin)
        }
    }

    private func awaitCooldown(origin: String) async throws {
        guard let until = getCooldown(origin: origin) else { return }
        let remaining = until.timeIntervalSinceNow
        if remaining <= 0 {
            clearCooldown(origin: origin, matching: until)
            return
        }
        if remaining > 2 {
            throw XmlyError("rate_limited", "请求过于频繁，请 \(Int(ceil(remaining))) 秒后重试", retryAfter: remaining, definitive: true)
        }
        try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
    }

    public static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
            .replacingOccurrences(of: "%20", with: "+")
    }

    public static func parseRetryAfter(_ value: String?) -> TimeInterval? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if let seconds = Double(value), seconds >= 0 {
            return seconds
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = formatter.date(from: value) {
            let delta = date.timeIntervalSinceNow
            return delta >= 0 ? delta : nil
        }
        return nil
    }
}
