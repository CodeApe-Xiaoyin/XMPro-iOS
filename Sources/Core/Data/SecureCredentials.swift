import Foundation
import Security

/// Stores Ximalaya credentials in iOS Keychain, with an app-sandbox fallback
/// file so self-signed / re-signed installs never silently lose accounts when
/// entitlements vary across sideloading tools.
public final class SecureCredentials {
    private let service = "com.teikengstudio.xmpro.credentials"
    private let fallbackFile: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.fallbackFile = directory.appendingPathComponent(".credentials.store")
    }

    public func save(_ credentials: Credentials) {
        lock.lock()
        defer { lock.unlock() }
        let dict = credentials.toDictionary()
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: []) else { return }

        // Save to Keychain
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: credentials.identity,
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        _ = SecItemAdd(addQuery as CFDictionary, nil)

        // Mirror to sandbox-private file (excluded from iCloud backup)
        var map = readFallbackLocked()
        map[credentials.identity] = dict
        writeFallbackLocked(map)
    }

    public func load(_ identity: String) -> Credentials? {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: identity,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cred = try? Credentials.fromDictionary(json) {
            return cred
        }

        let map = readFallbackLocked()
        if let dict = map[identity], let cred = try? Credentials.fromDictionary(dict) {
            return cred
        }
        return nil
    }

    public func remove(_ identity: String) {
        lock.lock()
        defer { lock.unlock() }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: identity,
        ]
        SecItemDelete(query as CFDictionary)

        var map = readFallbackLocked()
        map.removeValue(forKey: identity)
        writeFallbackLocked(map)
    }

    public func identities() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        var ids = Set<String>(readFallbackLocked().keys)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let items = result as? [[String: Any]] {
            for item in items {
                if let account = item[kSecAttrAccount as String] as? String {
                    ids.insert(account)
                }
            }
        }
        return Array(ids)
    }

    private func readFallbackLocked() -> [String: [String: String]] {
        guard let data = try? Data(contentsOf: fallbackFile),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: [String: String]] else {
            return [:]
        }
        return map
    }

    private func writeFallbackLocked(_ map: [String: [String: String]]) {
        do {
            try FileManager.default.createDirectory(
                at: fallbackFile.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONSerialization.data(withJSONObject: map, options: [])
            try data.write(to: fallbackFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fallbackFile.path)
            var url = fallbackFile
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        } catch {
            // Best-effort fallback
        }
    }
}
