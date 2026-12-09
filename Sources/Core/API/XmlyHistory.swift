import Foundation

public final class XmlyHistory {
    private static let material = "23627d1451047b8d257a96af5db359538f081d651df75b4aa169508547208159"
    private static let uidRegex = try! NSRegularExpression(pattern: "^[1-9][0-9]*$")

    private let client: XmlyClient

    public init(client: XmlyClient) {
        self.client = client
    }

    private func invalid(_ message: String) -> XmlyError {
        XmlyError("invalid_history", message)
    }

    private func context() throws -> [String: String] {
        let value = try client.context()
        let uid = value["uid"] ?? ""
        let range = NSRange(uid.startIndex..<uid.endIndex, in: uid)
        guard Self.uidRegex.firstMatch(in: uid, options: [], range: range) != nil else {
            throw XmlyError("auth_required", "历史同步需要有效的极速版登录态", definitive: true)
        }
        return value
    }

    public func records() async throws -> [HistoryRecord] {
        let ctx = try context()
        var items: [String: HistoryRecord] = [:]
        var pages: Set<String> = []
        for page in 1...50 {
            let response = try await client.request(
                method: "GET",
                origin: XmlyClient.mobileOrigin,
                path: "/nyx/v1/history/query/android",
                query: [
                    "pageId": String(page),
                    "pageSize": "100",
                    "syncPoint": "0",
                    "uid": ctx["uid"] ?? "",
                ]
            )
            let dataObj = try extractData(response)
            guard let raw = dataObj["listenModels"] as? [Any],
                  let more = dataObj["hasMore"] as? Bool,
                  raw.count <= 100 else {
                throw invalid("历史分页格式无效")
            }
            if !raw.isEmpty {
                let fpData = (try? JSONSerialization.data(withJSONObject: raw, options: [.sortedKeys])) ?? Data()
                let fp = String(data: fpData, encoding: .utf8) ?? ""
                if !pages.insert(fp).inserted {
                    throw XmlyError("repeated_page", "历史服务返回重复分页")
                }
            }
            for item in raw {
                guard let dict = item as? [String: Any],
                      let record = normalize(dict) else { continue }
                if let existing = items[record.track.id], existing.updatedAt >= record.updatedAt {
                    continue
                }
                items[record.track.id] = record
            }
            if !more {
                return items.values.sorted { $0.updatedAt > $1.updatedAt }
            }
            if raw.isEmpty { throw invalid("历史分页未返回记录") }
        }
        throw XmlyError("history_limit", "历史记录超过 5000 条上限")
    }

    public func newest(limit: Int = 100) async throws -> [HistoryRecord] {
        if limit <= 0 { return [] }
        let ctx = try context()
        var items: [String: HistoryRecord] = [:]
        var page = 1
        while items.count < limit && page <= 50 {
            let response = try await client.request(
                method: "GET",
                origin: XmlyClient.mobileOrigin,
                path: "/nyx/v1/history/query/android",
                query: [
                    "pageId": String(page),
                    "pageSize": "100",
                    "syncPoint": "0",
                    "uid": ctx["uid"] ?? "",
                ]
            )
            let dataObj = try extractData(response)
            guard let raw = dataObj["listenModels"] as? [Any] else { break }
            for item in raw {
                guard let dict = item as? [String: Any],
                      let record = normalize(dict) else { continue }
                if let existing = items[record.track.id], existing.updatedAt >= record.updatedAt {
                    continue
                }
                items[record.track.id] = record
                if items.count >= limit { break }
            }
            if (dataObj["hasMore"] as? Bool) != true || raw.isEmpty { break }
            page += 1
        }
        return items.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func sync(track: Track, positionSeconds: Double, startedAtMs: Int64, endedAtMs: Int64) async throws {
        guard track.id.hasPrefix("xmly:") else {
            throw XmlyError("invalid_history", "只能同步喜马拉雅声音", definitive: true)
        }
        var position = positionSeconds
        if !position.isFinite || position < 0 || position > 2_147_483_647 {
            throw XmlyError("invalid_history", "播放进度无效", definitive: true)
        }
        var ended = endedAtMs
        if startedAtMs <= 0 || startedAtMs > ended || ended > 2_115_354_119_000 {
            throw XmlyError("invalid_history", "收听起止时间无效", definitive: true)
        }
        if track.duration.isFinite && track.duration > 0 {
            position = max(0, min(position, track.duration))
        }
        if ended == startedAtMs {
            ended = max(ServerClock.shared.now(), startedAtMs)
        }
        let album = track.albumKey
        if album.isEmpty {
            throw XmlyError("invalid_history", "缺少专辑标识", definitive: true)
        }
        let direction = track.direction
        if direction != 0 && direction != 1 {
            throw XmlyError("invalid_history", "专辑播放顺序无效", definitive: true)
        }
        let record: [String: Any] = [
            "endedAt": String(ended),
            "startedAt": String(startedAtMs),
            "type": "1",
            "itemId": album,
            "childId": track.number,
            "breakSecond": String(Int(position)),
            "direction": direction,
        ]
        let mergeData = try JSONSerialization.data(withJSONObject: [record], options: [])
        let mergeJson = String(data: mergeData, encoding: .utf8) ?? "[]"
        let params = ["mergeRecords": mergeJson]
        var sigInput = try context()
        for (k, v) in params { sigInput[k] = v }
        let sig = Self.signature(sigInput)
        var form = params
        form["signature"] = sig
        let response = try await client.request(
            method: "POST",
            origin: client.collector,
            path: "/nyx/v1/history/merge/android",
            form: form,
            readOnly: true
        )
        let dataObj = try extractData(response)
        let syncPoint: Int64
        if let n = dataObj["syncPoint"] as? NSNumber {
            syncPoint = n.int64Value
        } else if let s = dataObj["syncPoint"] as? String, let v = Int64(s) {
            syncPoint = v
        } else {
            syncPoint = -1
        }
        if syncPoint < 0 {
            throw XmlyError("history_unconfirmed", "未能确认历史进度同步")
        }
    }

    public func delete(record: HistoryRecord) async throws {
        let ctx = try context()
        let album = record.track.albumKey
        if album.isEmpty { throw invalid("缺少专辑标识") }
        let params: [String: String] = [
            "itemId": album,
            "childId": record.track.number,
            "type": "1",
            "deleteTime": String(ServerClock.shared.now()),
        ]
        var sigInput = ctx
        for (k, v) in params { sigInput[k] = v }
        var form = params
        form["signature"] = Self.signature(sigInput)
        _ = try await client.request(
            method: "POST",
            origin: client.collector,
            path: "/nyx/v1/history/delete/android",
            form: form,
            readOnly: false
        )
    }

    public static func signature(_ params: [String: String]) -> String {
        var text = ""
        for key in params.keys.sorted() {
            text += "\(key)=\(params[key] ?? "")&"
        }
        text += material
        let loweredBytes = Data(text.utf8).map { byte -> UInt8 in
            (byte >= 65 && byte <= 90) ? (byte + 32) : byte
        }
        return XmlyCrypto.md5Hex(Data(loweredBytes))
    }

    private func extractData(_ response: [String: Any]) throws -> [String: Any] {
        var data = response["data"]
        if let str = data as? String, let d = str.data(using: .utf8) {
            data = try? JSONSerialization.jsonObject(with: d)
        }
        guard let dict = data as? [String: Any] else {
            throw invalid("历史记录格式无效")
        }
        return dict
    }

    private func normalize(_ raw: [String: Any]) -> HistoryRecord? {
        let type = integer(raw["type"])
        if type != 1 && type != 9 { return nil }
        if integer(raw["deleteTime"]) > 0 { return nil }
        guard let trackId = try? XmlyIdentifiers.identifier("\(raw["childId"] ?? "")"),
              let albumId = try? XmlyIdentifiers.identifier("\(raw["itemId"] ?? "")") else {
            return nil
        }
        let duration = max(0, min(integer(raw["length"]), 2_147_483_647))
        var position = Double(max(0, min(integer(raw["breakSecond"]), 2_147_483_647)))
        if duration > 0 {
            position = max(0, min(position, Double(duration)))
        }
        let coverStr = "\(raw["itemCoverUrl"] ?? "")"
        let plain: [String: Any] = ["albumId": albumId, "cover_url": coverStr]
        guard let track = try? Track(
            rawId: trackId,
            title: (raw["childTitle"] as? String) ?? "",
            album: (raw["itemTitle"] as? String) ?? "",
            albumId: albumId,
            duration: Double(duration),
            coverUrl: XmlyIdentifiers.coverUrl(plain)
        ) else { return nil }
        return HistoryRecord(
            track: track,
            positionSeconds: position,
            updatedAt: max(0, min(integer(raw["endedAt"]), 2_115_354_119_000))
        )
    }

    private func integer(_ value: Any?) -> Int64 {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            return n.int64Value
        }
        if let s = value as? String, let v = Int64(s) { return v }
        return 0
    }
}
