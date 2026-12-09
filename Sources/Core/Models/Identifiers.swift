import Foundation

public enum XmlyIdentifiers {
    public static let albumPageSize = 200
    public static let maxUsageSeconds = 24 * 60 * 60

    private static let idRegex = try! NSRegularExpression(pattern: "^(?:xmly:)?([1-9][0-9]{0,18})$")
    private static let digitsRegex = try! NSRegularExpression(pattern: "^[0-9]+$")
    private static let episodeHintRegex = try! NSRegularExpression(pattern: "第\\s*(\\d{1,6})\\s*[集话回期]")

    private static let coverKeys = [
        "coverLarge",
        "coverWebLarge",
        "coverOrigin",
        "coverMiddle",
        "coverSmall",
        "cover_path",
        "album_cover_path",
        "cover_url",
        "albumImage",
        "albumCoverPath",
        "cover",
    ]

    private static let publicRawKeys = [
        "id", "trackId", "albumId", "album_id", "title", "nickname", "albumTitle", "album_title",
        "duration", "orderNo", "orderNum", "order_no", "episode", "sequence", "index", "officialPosition",
        "isPaid", "is_paid", "isAuthorized", "intro", "coverLarge", "coverMiddle", "coverSmall",
        "cover_path", "album_cover_path", "cover_url", "albumImage", "tracks", "totalCount", "total",
        "year", "date",
    ]

    public static func identifier(_ value: String) throws -> String {
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = idRegex.firstMatch(in: value, options: [], range: range),
              let capture = Range(match.range(at: 1), in: value) else {
            throw XmlyError("invalid_id", "喜马拉雅 ID 必须是正整数或 xmly:正整数", definitive: true)
        }
        return String(value[capture])
    }

    public static func positive(_ value: Any?) -> Int? {
        let text: String
        switch value {
        case let s as String:
            text = s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return nil }
            let doubleVal = n.doubleValue
            if floor(doubleVal) != doubleVal { return nil }
            text = String(n.int64Value)
        case let i as Int:
            text = String(i)
        default:
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard digitsRegex.firstMatch(in: text, options: [], range: range) != nil,
              let number = Int64(text),
              number >= 1, number <= Int64(Int32.max) else {
            return nil
        }
        return Int(number)
    }

    public static func mediaUri(_ value: String) throws -> String {
        if value.isEmpty || value.count > 16384 {
            throw XmlyError("invalid_media", "音频地址无效")
        }
        if value.unicodeScalars.contains(where: { $0.value <= 0x20 }) {
            throw XmlyError("invalid_media", "音频地址无效")
        }
        guard let components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil else {
            throw XmlyError("invalid_media", "音频地址无效")
        }
        if scheme == "http" && (components.port == nil || components.port == 80) &&
            (host == "xmcdn.com" || host.hasSuffix(".xmcdn.com") ||
             host == "ximalaya.com" || host.hasSuffix(".ximalaya.com")) {
            return "https://" + value.dropFirst("http://".count)
        }
        return value
    }

    public static func coverUrl(_ raw: [String: Any]) -> String? {
        for key in coverKeys {
            guard let value = raw[key] as? String, !value.isEmpty, value.count <= 16384 else { continue }
            if value.unicodeScalars.contains(where: { $0.value <= 0x20 }) { continue }
            let normalized = value.hasPrefix("//") ? "https:" + value : value
            if let components = URLComponents(string: normalized),
               let scheme = components.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               let host = components.host?.lowercased(), !host.isEmpty,
               components.user == nil, components.password == nil {
                if scheme == "http" && (host == "xmcdn.com" || host.hasSuffix(".xmcdn.com")) {
                    return "https://" + normalized.dropFirst("http://".count)
                }
                return normalized
            }
            // Support bare xmcdn object paths (e.g. group1/M00/...)
            if !normalized.contains(":"), let cdn = cdnUrl(normalized) {
                return cdn
            }
        }
        return nil
    }

    public static func cdnUrl(_ raw: String?) -> String? {
        let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if value.isEmpty || value.count > 16384 { return nil }
        if value.unicodeScalars.contains(where: { $0.value <= 0x20 }) { return nil }
        if value.hasPrefix("//") { return "https:" + value }
        if value.hasPrefix("http://") { return "https://" + value.dropFirst("http://".count) }
        if value.hasPrefix("https://") { return value }
        let trimmed = value.drop(while: { $0 == "/" })
        return "https://imagev2.xmcdn.com/" + trimmed
    }

    public static func publicRaw(_ raw: [String: Any]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        for key in publicRawKeys {
            guard let value = raw[key] else { continue }
            if let s = value as? String {
                result[key] = .string(s)
            } else if let n = value as? NSNumber {
                if CFGetTypeID(n) == CFBooleanGetTypeID() {
                    result[key] = .bool(n.boolValue)
                } else {
                    result[key] = .number(n.doubleValue)
                }
            } else if let b = value as? Bool {
                result[key] = .bool(b)
            } else if let i = value as? Int {
                result[key] = .number(Double(i))
            } else if let d = value as? Double {
                result[key] = .number(d)
            }
        }
        if let userInfo = raw["userInfo"] as? [String: Any],
           let nickname = userInfo["nickname"] as? String {
            result["userInfo"] = .object(["nickname": .string(nickname)])
        }
        return result
    }

    public static func episodeHint(_ title: String) -> Int? {
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        guard let match = episodeHintRegex.firstMatch(in: title, options: [], range: range),
              let capture = Range(match.range(at: 1), in: title) else {
            return nil
        }
        return Int(title[capture])
    }
}

public enum JSONValue: Codable, Equatable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .object(let o): try container.encode(o)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        if case .number(let n) = self { return Int(n) }
        return nil
    }

    public var anyObject: Any {
        switch self {
        case .string(let s): return s
        case .number(let n):
            if floor(n) == n, n >= Double(Int64.min), n <= Double(Int64.max) {
                return Int64(n)
            }
            return n
        case .bool(let b): return b
        case .object(let o): return o.mapValues { $0.anyObject }
        case .array(let a): return a.map { $0.anyObject }
        case .null: return NSNull()
        }
    }
}
