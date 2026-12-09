import Foundation

public final class ServerClock {
    public static let shared = ServerClock()

    private let maxDriftMs: Int64 = 24 * 60 * 60 * 1000
    private let lock = NSLock()
    private var offsetMs: Int64 = 0

    private static let rfc1123Formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    public var synced: Bool {
        lock.lock()
        defer { lock.unlock() }
        return offsetMs != 0
    }

    public func now() -> Int64 {
        let local = Int64(Date().timeIntervalSince1970 * 1000)
        lock.lock()
        let offset = offsetMs
        lock.unlock()
        return local + offset
    }

    public func observeMillis(_ raw: Int64) {
        guard raw > 0 else { return }
        let millis = raw < 100_000_000_000 ? raw * 1000 : raw
        let local = Int64(Date().timeIntervalSince1970 * 1000)
        let drift = millis - local
        if abs(drift) > maxDriftMs { return }
        if abs(drift) < 1_000 { return }
        lock.lock()
        offsetMs = drift
        lock.unlock()
    }

    public func observePayload(_ payload: [String: Any]) {
        if let n = payload["timestamp"] as? NSNumber {
            observeMillis(n.int64Value)
        } else if let s = payload["timestamp"] as? String, let v = Int64(s) {
            observeMillis(v)
        }
    }

    public func observeDateHeader(_ value: String?) {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let date = Self.rfc1123Formatter.date(from: value) {
            observeMillis(Int64(date.timeIntervalSince1970 * 1000))
        }
    }
}
