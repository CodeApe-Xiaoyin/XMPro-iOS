import CommonCrypto
import CryptoKit
import Foundation
import Security

public enum XmlyCrypto {
    public static let playKey: Data = hexToData("bf56792c145e706d1dd26c04feba6a8c")
    public static let durationKey: Data = Data("jkq1hsksjxg4mf2y".utf8)
    private static let ticketMaterial: Data = hexToData("b0b1a8ac34e66efa95c7f4157cf8b6ba33dfc2075e41fb964f2e12dcaa")
    private static let activityMaterial = "q35435432sadks2i3546p2ndkcaqiwurhqfebt4kn"
    private static let allowedBase64Regex = try! NSRegularExpression(pattern: "^[A-Za-z0-9+/_\\-]*={0,2}$")

    public static func hexToData(_ hex: String) -> Data {
        var data = Data(capacity: hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            let byte = UInt8(hex[idx..<next], radix: 16) ?? 0
            data.append(byte)
            idx = next
        }
        return data
    }

    public static func md5Hex(_ data: Data) -> String {
        let digest = Insecure.MD5.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func md5Data(_ data: Data) -> Data {
        Data(Insecure.MD5.hash(data: data))
    }

    public static func sha256Data(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    public static func sha256Hex(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func base64UrlNoPad(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func aesECB(operation: CCOperation, data: Data, key: Data) throws -> Data {
        let outCapacity = data.count + kCCBlockSizeAES128
        var outBytes = Data(count: outCapacity)
        var outLength: size_t = 0
        let status = outBytes.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        keyPtr.baseAddress,
                        key.count,
                        nil,
                        inPtr.baseAddress,
                        data.count,
                        outPtr.baseAddress,
                        outCapacity,
                        &outLength
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw XmlyError("invalid_encoding", "喜马拉雅播放协议加解密失败")
        }
        outBytes.count = outLength
        return outBytes
    }

    public static func encrypt(_ json: String, key: Data) throws -> String {
        let raw = Data(json.utf8)
        if raw.count > 2 * 1024 * 1024 {
            throw XmlyError("invalid_encoding", "协议数据过大")
        }
        let encrypted = try aesECB(operation: CCOperation(kCCEncrypt), data: raw, key: key)
        let encoded = base64UrlNoPad(encrypted)
        var lines: [Substring] = []
        var idx = encoded.startIndex
        while idx < encoded.endIndex {
            let end = encoded.index(idx, offsetBy: 76, limitedBy: encoded.endIndex) ?? encoded.endIndex
            lines.append(encoded[idx..<end])
            idx = end
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func decrypt(_ value: String, key: Data) throws -> String {
        do {
            if value.count > 4 * 1024 * 1024 {
                throw XmlyError("invalid_encoding", "too long")
            }
            let text = value
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "")
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            guard allowedBase64Regex.firstMatch(in: text, options: [], range: range) != nil else {
                throw XmlyError("invalid_encoding", "invalid alphabet")
            }
            var normalized = text
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let padLen = (4 - (normalized.count % 4)) % 4
            if padLen > 0 {
                normalized += String(repeating: "=", count: padLen)
            }
            guard let bytes = Data(base64Encoded: normalized), !bytes.isEmpty, bytes.count % 16 == 0 else {
                throw XmlyError("invalid_encoding", "invalid length")
            }
            let plain = try aesECB(operation: CCOperation(kCCDecrypt), data: bytes, key: key)
            guard let str = String(data: plain, encoding: .utf8) else {
                throw XmlyError("invalid_encoding", "invalid utf8")
            }
            return str
        } catch {
            throw XmlyError("invalid_encoding", "喜马拉雅播放协议解码失败，可能需要更新客户端协议")
        }
    }

    public static func activitySignature(_ params: [String: String]) -> String {
        var canonical = ""
        for key in params.keys.sorted() {
            canonical += key
            canonical += "="
            canonical += params[key] ?? ""
            canonical += "&"
        }
        canonical += activityMaterial
        let loweredBytes = Data(canonical.utf8).map { byte -> UInt8 in
            (byte >= 65 && byte <= 90) ? (byte + 32) : byte
        }
        return md5Hex(Data(loweredBytes))
    }

    public static func freshTicket(
        credentials: Credentials,
        attributes: String? = nil,
        nowSeconds: Int64? = nil
    ) -> String {
        let identity = md5Data(Data("\(credentials.uid)|\(credentials.deviceId)".utf8))
        var uuid = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, uuid.count, &uuid)
        uuid[6] = (uuid[6] & 0x0F) | 0x40
        uuid[8] = (uuid[8] & 0x3F) | 0x80

        let seconds = nowSeconds ?? (ServerClock.shared.now() / 1000)
        var payload = Data(count: 36)
        payload[0] = UInt8((seconds >> 24) & 0xFF)
        payload[1] = UInt8((seconds >> 16) & 0xFF)
        payload[2] = UInt8((seconds >> 8) & 0xFF)
        payload[3] = UInt8(seconds & 0xFF)
        for i in 0..<16 {
            payload[4 + i] = identity[i]
            payload[20 + i] = uuid[i] ^ identity[i]
        }

        let attrStr = attributes ?? "b=lite&s=lite_track_play_url&&u=\(credentials.uid)"
        let suffix = Data("com.ximalaya.ting.lite!1.3.24!3.4.10.3!\(attrStr)".utf8)

        var digestInput = Data()
        digestInput.append(payload)
        digestInput.append(Data("TAC".utf8))
        digestInput.append(ticketMaterial)
        digestInput.append(suffix)
        let digest = sha256Data(digestInput)

        var body = Data()
        body.append(payload)
        body.append(digest)
        body.append(suffix)
        return "TAC" + base64UrlNoPad(body)
    }

    public static func randomUUIDv4() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, 16, &bytes)
        bytes[6] = (bytes[6] & 0x0F) | 0x40
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let p1 = hex.prefix(8)
        let p2 = hex.dropFirst(8).prefix(4)
        let p3 = hex.dropFirst(12).prefix(4)
        let p4 = hex.dropFirst(16).prefix(4)
        let p5 = hex.dropFirst(20)
        return "\(p1)-\(p2)-\(p3)-\(p4)-\(p5)"
    }
}
