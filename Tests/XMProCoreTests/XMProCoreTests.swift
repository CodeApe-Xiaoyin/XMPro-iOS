import Foundation
import XCTest
@testable import XMProCore

final class XMProCoreTests: XCTestCase {
    func testPlayPayloadEncryptDecryptRoundTrip() throws {
        let json = #"{"trackId":123456,"bitRate":64000,"duration":301}"#
        let envelope = try XmlyCrypto.encrypt(json, key: XmlyCrypto.playKey)
        XCTAssertTrue(envelope.hasSuffix("\n"))
        XCTAssertEqual(json, try XmlyCrypto.decrypt(envelope, key: XmlyCrypto.playKey))
    }

    func testDecryptUnwrappedBase64Url() throws {
        let json = #"{"title":"第一集","ok":true}"#
        let envelope = try XmlyCrypto.encrypt(json, key: XmlyCrypto.durationKey)
        let flattened = envelope.replacingOccurrences(of: "\n", with: "")
        XCTAssertEqual(json, try XmlyCrypto.decrypt(flattened, key: XmlyCrypto.durationKey))
    }

    func testDecryptRejectsMalformedInput() {
        for bad in ["", "not base64!!", "QUJD"] {
            XCTAssertThrowsError(try XmlyCrypto.decrypt(bad, key: XmlyCrypto.playKey)) { err in
                XCTAssertEqual((err as? XmlyError)?.code, "invalid_encoding")
            }
        }
    }

    func testActivitySignatureMatchesKotlinVectors() {
        XCTAssertEqual(
            "a6fec7af506479d08f411bf040d8c762",
            XmlyCrypto.activitySignature(["a": "b", "z": "Z"])
        )
        XCTAssertEqual(
            "4a8f64e65478ecc6c823c708bb70c9b0",
            XmlyCrypto.activitySignature(["uid": "123", "count": "2"])
        )
    }

    func testHistorySignatureMatchesKotlinVector() {
        XCTAssertEqual(
            "2b9b3889caf58e979e28ee0265c960d3",
            XmlyHistory.signature(["token": "abc", "uid": "1"])
        )
        XCTAssertEqual(
            XmlyHistory.signature(["a": "1", "b": "2"]),
            XmlyHistory.signature(["b": "2", "a": "1"])
        )
        XCTAssertEqual(32, XmlyHistory.signature(["title": "测试"]).count)
    }

    func testTicketLayoutAndSuffix() throws {
        let cred = try Credentials(rawToken: "123456&abcdef", rawDeviceId: "android-0123456789abcdef")
        let ticket = XmlyCrypto.freshTicket(credentials: cred, nowSeconds: 1_700_000_000)
        XCTAssertTrue(ticket.hasPrefix("TAC"))
        var b64 = String(ticket.dropFirst(3))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = (4 - b64.count % 4) % 4
        if pad > 0 { b64 += String(repeating: "=", count: pad) }
        let body = try XCTUnwrap(Data(base64Encoded: b64))
        let suffix = "com.ximalaya.ting.lite!1.3.24!3.4.10.3!b=lite&s=lite_track_play_url&&u=123456"
        XCTAssertEqual(body.count, 4 + 16 + 16 + 32 + suffix.utf8.count)
        let seconds = (Int64(body[0]) << 24) | (Int64(body[1]) << 16) | (Int64(body[2]) << 8) | Int64(body[3])
        XCTAssertEqual(seconds, 1_700_000_000)
        let suffixData = body.suffix(suffix.utf8.count)
        XCTAssertEqual(String(data: suffixData, encoding: .utf8), suffix)
    }

    func testLoginMobileRSAEncryptionAndSignature() throws {
        let first = try XmlyLogin.encryptMobile("13800000000")
        let second = try XmlyLogin.encryptMobile("13800000000")
        XCTAssertNotEqual(first, second)
        let bytes = try XCTUnwrap(Data(base64Encoded: first))
        XCTAssertEqual(bytes.count, 128)
        XCTAssertTrue(bytes.contains(where: { $0 != 0 }))

        let sig1 = XmlyLogin.signature(["b": "2", "a": "1"])
        let sig2 = XmlyLogin.signature(["a": "1", "b": "2"])
        XCTAssertEqual(sig1, sig2)
        XCTAssertEqual(sig1.count, 40)
    }

    func testCredentialsParsing() throws {
        let cookie = "1&_token=123456&abcdef; 1&_device=android&device-id-1&3.4.10; channel=and-f5"
        let parsed = try Credentials.parse(cookie)
        XCTAssertEqual(parsed.token, "123456&abcdef")
        XCTAssertEqual(parsed.deviceId, "device-id-1")
        XCTAssertEqual(parsed.uid, "123456")

        let nestedJson = #"{"xmly":{"config":{"token":"123456&abcdef","device_id":"dev-1"}}}"#
        let fromJson = try Credentials.parse(nestedJson)
        XCTAssertEqual(fromJson.token, "123456&abcdef")
        XCTAssertEqual(fromJson.deviceId, "dev-1")

        XCTAssertFalse(parsed.description.contains("abcdef"))
    }

    func testIdentifiersAndBackupRoundTrip() throws {
        XCTAssertEqual(try XmlyIdentifiers.identifier("xmly:12345"), "12345")
        XCTAssertEqual(XmlyIdentifiers.episodeHint("第 2347 集 测试"), 2347)
        XCTAssertEqual(
            XmlyIdentifiers.coverUrl(["coverLarge": "http://image.xmcdn.com/a.jpg"]),
            "https://image.xmcdn.com/a.jpg"
        )

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = AppContainer(directory: dir)
        container.setThemeMode("dark")
        container.setOledBlack(true)
        let backup = BackupManager(container: container)
        let exported = try backup.exportData(includeCredentials: false)
        container.setThemeMode("light")
        _ = try backup.importData(exported)
        XCTAssertEqual(container.themeMode(), "dark")
        XCTAssertTrue(container.oledBlack())
    }
}
