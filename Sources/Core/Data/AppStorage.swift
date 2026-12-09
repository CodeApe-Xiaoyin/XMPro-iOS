import Foundation

public struct StorageError: Error, LocalizedError {
    public let code: String
    public let message: String
    public init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }
    public var errorDescription: String? { message }
}

/// High-performance single-writer state store.
///
/// Reads hit an in-memory dictionary directly (no JSON round-trip), and writes
/// coalesce on a dedicated background serial I/O queue so UI sliders, playback
/// ticks, and navigation never stall the main thread.
public final class AppStorage {
    public static let maxStateBytes = 64 * 1024 * 1024
    private static let secretKeys: Set<String> = [
        "token", "device_id", "deviceId", "cookie", "cookie2", "x-tk",
        "headers", "password", "verificationCode",
    ]

    public let directory: URL
    private let stateURL: URL
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.teikengstudio.xmpro.storage.io", qos: .utility)
    private var current: [String: Any]
    private var pendingFlushWork: DispatchWorkItem?

    public init(directory: URL) throws {
        self.directory = directory
        self.stateURL = directory.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: stateURL.path) {
            self.current = try Self.readState(from: stateURL)
        } else {
            self.current = Self.defaultState()
        }
    }

    public static func defaultState() -> [String: Any] {
        [
            "schemaVersion": 1,
            "activeAccountId": NSNull(),
            "primaryAccountId": NSNull(),
            "settings": [String: Any](),
            "accounts": [String: Any](),
            "downloads": [Any](),
            "library": [String: Any](),
            "officialProgress": [String: Any](),
            "queue": [String: Any](),
        ]
    }

    /// Fast read of the current in-memory state (copy-on-write value semantics for Swift dictionaries).
    public func state() -> [String: Any] {
        lock.lock()
        let snapshot = current
        lock.unlock()
        return snapshot
    }

    /// Mutates state immediately in memory and schedules an async atomic flush to disk.
    public func transaction(immediateDiskFlush: Bool = false, _ update: (inout [String: Any]) -> Void) throws {
        lock.lock()
        var next = current
        update(&next)
        do {
            try Self.validateShallow(next)
        } catch {
            lock.unlock()
            throw error
        }
        current = next
        let snapshot = next
        lock.unlock()

        if immediateDiskFlush {
            let data = try JSONSerialization.data(withJSONObject: snapshot, options: [])
            if data.count > Self.maxStateBytes {
                throw StorageError("too_large", "资料超过大小限制，未保存更改")
            }
            try data.write(to: stateURL, options: [.atomic])
        } else {
            scheduleFlush()
        }
    }

    /// Flushes any pending changes to disk synchronously (used on app background).
    public func flushNow() {
        lock.lock()
        pendingFlushWork?.cancel()
        pendingFlushWork = nil
        let snapshot = current
        lock.unlock()

        ioQueue.async { [stateURL] in
            guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: []),
                  data.count <= Self.maxStateBytes else { return }
            try? data.write(to: stateURL, options: [.atomic])
        }
    }

    private func scheduleFlush() {
        lock.lock()
        pendingFlushWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let snapshot = self.current
            self.lock.unlock()
            guard let data = try? JSONSerialization.data(withJSONObject: snapshot, options: []),
                  data.count <= Self.maxStateBytes else { return }
            try? data.write(to: self.stateURL, options: [.atomic])
        }
        pendingFlushWork = work
        lock.unlock()
        ioQueue.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private static func readState(from url: URL) throws -> [String: Any] {
        do {
            let data = try Data(contentsOf: url)
            if data.count > maxStateBytes { throw StorageError("too_large", "资料过大") }
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw StorageError("corrupt", "资料文件损坏")
            }
            try validate(parsed)
            return parsed
        } catch {
            return defaultState()
        }
    }

    public static func validateShallow(_ value: [String: Any]) throws {
        guard (value["schemaVersion"] as? NSNumber)?.intValue == 1,
              value["settings"] is [String: Any],
              value["accounts"] is [String: Any],
              value["downloads"] is [Any],
              value["library"] is [String: Any],
              value["queue"] is [String: Any] else {
            throw StorageError("corrupt", "资料格式无效，未保存更改")
        }
    }

    public static func validate(_ value: [String: Any]) throws {
        try validateShallow(value)
        try inspect(value)
    }

    private static func inspect(_ node: Any) throws {
        if let dict = node as? [String: Any] {
            for (k, v) in dict {
                if secretKeys.contains(k) {
                    throw StorageError("secret_in_state", "登录秘密不能写入资料文件")
                }
                try inspect(v)
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                try inspect(item)
            }
        } else if let n = node as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            if !n.doubleValue.isFinite {
                throw StorageError("corrupt", "资料包含无效数字")
            }
        }
    }
}
