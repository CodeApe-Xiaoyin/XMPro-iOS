import Foundation

public struct BackupImportResult: Equatable {
    public let accounts: Int
    public let subscriptions: Int
}

public final class BackupManager {
    private let container: AppContainer

    public init(container: AppContainer) {
        self.container = container
    }

    public func exportData(includeCredentials: Bool) throws -> Data {
        var payload: [String: Any] = [
            "app": "XMPro",
            "version": 1,
            "exportedAt": Int64(Date().timeIntervalSince1970 * 1000),
            "state": container.storageState(),
        ]
        if includeCredentials {
            var accounts: [[String: Any]] = []
            for identity in container.credentialIdentities() {
                guard let cred = container.credentialsFor(identity) else { continue }
                accounts.append([
                    "identity": identity,
                    "token": cred.token,
                    "deviceId": cred.deviceId,
                ])
            }
            payload["accounts"] = accounts
        }
        guard JSONSerialization.isValidJSONObject(payload) else {
            throw XmlyError("invalid_backup", "当前资料包含无法导出的无效数据", definitive: true)
        }
        return try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
    }

    public func importData(_ data: Data) throws -> BackupImportResult {
        guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XmlyError("invalid_backup", "备份文件不是有效的 JSON", definitive: true)
        }
        guard (payload["app"] as? String) == "XMPro" else {
            throw XmlyError("invalid_backup", "不是 XMPro 的备份文件", definitive: true)
        }
        guard let state = payload["state"] as? [String: Any],
              (state["schemaVersion"] as? NSNumber)?.intValue == 1 else {
            throw XmlyError("invalid_backup", "备份版本不受支持或缺少资料数据", definitive: true)
        }

        var restored: [Credentials] = []
        if let accounts = payload["accounts"] as? [[String: Any]] {
            for item in accounts {
                let token = (item["token"] as? String) ?? ""
                let device = (item["deviceId"] as? String) ?? (item["device_id"] as? String) ?? ""
                if token.isEmpty || device.isEmpty { continue }
                if let cred = try? Credentials(rawToken: token, rawDeviceId: device) {
                    restored.append(cred)
                }
            }
        }

        try container.replaceState(state)
        for cred in restored {
            container.saveCredentials(cred)
        }
        container.loadActiveAccount()

        let libCount = (state["library"] as? [String: Any])?.count ?? 0
        return BackupImportResult(accounts: restored.count, subscriptions: libCount)
    }
}
