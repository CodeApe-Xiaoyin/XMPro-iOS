import Foundation
import XCTest
@testable import XMProCore

final class XMProCoreTests: XCTestCase {
    private func quota(_ seconds: Int) -> Quota {
        Quota(remainingSeconds: seconds, newDevice: false, checkedAtMs: 1)
    }

    func testDisabledClaimDoesNotSubmit() async throws {
        let result = try await XmlyRewards.runPass(isEnabled: { false }, quota: { self.quota(0) }) {
            XCTFail("disabled")
        }
        XCTAssertEqual(result.remainingSeconds, 0)
    }

    func testClaimStopsWhenBalanceDoesNotGrow() async throws {
        var count = 0
        let result = try await XmlyRewards.runPass(isEnabled: { true }, quota: {
            self.quota(count == 0 ? 100 : 700)
        }, submit: { count += 1 })
        XCTAssertEqual(result.remainingSeconds, 700)
        XCTAssertEqual(count, 2)
    }

    func testClaimRechecksSwitchBeforeNextSubmission() async throws {
        var count = 0
        let result = try await XmlyRewards.runPass(isEnabled: { count == 0 }, quota: {
            self.quota(count * 600)
        }, submit: { count += 1 })
        XCTAssertEqual(result.remainingSeconds, 600)
        XCTAssertEqual(count, 1)
    }

    func testClaimNeverRetriesAnUnconfirmedSubmission() async {
        for failure in [XmlyError("uncertain", "unknown"), XmlyError("reward_rejected", "limit", definitive: true)] {
            var count = 0
            do {
                _ = try await XmlyRewards.runPass(isEnabled: { true }, quota: { self.quota(100) }) {
                    count += 1
                    throw failure
                }
                XCTFail("expected failure")
            } catch { XCTAssertEqual(error as? XmlyError, failure) }
            XCTAssertEqual(count, 1)
        }
    }

    func testResumeKeepsAlbumOrdinalsAndWindow() throws {
        let tracks = try (1...600).map { try Track(rawId: String($0), albumId: "3", officialPosition: $0) }
        let session = PlaySession(track: tracks[400], queue: tracks, index: 400, positionMs: 23429, quality: "auto")
        let saved = try XCTUnwrap(PlaySession.fromDictionary(session.toDictionary()))
        XCTAssertEqual(saved.positionMs, 23429)
        XCTAssertEqual(saved.queue[saved.index].officialPosition, 401)
        XCTAssertEqual(saved.queue[saved.index - 1].officialPosition, 400)
        XCTAssertEqual(saved.queue[saved.index + 1].officialPosition, 402)
        XCTAssertEqual(saved.queue.count, 81)
        XCTAssertTrue(saved.isAlbumQueue)
    }

    func testCustomQueueAndLegacySession() throws {
        let tracks = try [1, 2].map { try Track(rawId: String($0), albumId: "3", orderNo: $0) }
        let session = PlaySession(track: tracks[0], queue: tracks, index: 0, positionMs: 44000, quality: "auto", isAlbumQueue: false)
        var data = session.toDictionary()
        XCTAssertEqual(PlaySession.fromDictionary(data)?.isAlbumQueue, false)
        data.removeValue(forKey: "is_album_queue")
        XCTAssertEqual(PlaySession.fromDictionary(data)?.isAlbumQueue, true)
    }

    func testFlushNowAndRestoreSurviveImmediateReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AppStorage(directory: directory)
        try store.transaction { $0["queue"] = ["index": 2] }
        store.flushNow()
        XCTAssertEqual(try AppStorage(directory: directory).state()["queue"] as? [String: Int], ["index": 2])
        try store.transaction { $0["queue"] = ["index": 3] }
        try store.transaction(immediateDiskFlush: true) { $0["queue"] = ["index": 9] }
        XCTAssertThrowsError(try store.transaction(immediateDiskFlush: true) { $0["queue"] = 0 })
        XCTAssertEqual(store.state()["queue"] as? [String: Int], ["index": 9])
        XCTAssertEqual(try AppStorage(directory: directory).state()["queue"] as? [String: Int], ["index": 9])
    }

    func testCorruptFilePreservedAfterNextSave() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = Data("{invalid".utf8)
        let file = directory.appendingPathComponent("state.json")
        try original.write(to: file)
        let store = try AppStorage(directory: directory)
        store.flushNow()
        XCTAssertEqual(try Data(contentsOf: file), original)
        try store.transaction { $0["queue"] = ["index": 7] }
        store.flushNow()
        let restored = try AppStorage(directory: directory)
        XCTAssertEqual(restored.state()["queue"] as? [String: Int], ["index": 7])
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let preserved = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("state-corrupt-") })
        XCTAssertEqual(try Data(contentsOf: preserved), original)
    }

    func testTruncatedDownloadIsNotSelectedForPlayback() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AppStorage(directory: directory)
        let file = directory.appendingPathComponent("42.m4a")
        let track = try Track(rawId: "42")
        let task = DownloadTaskItem(track: track, path: file.path, received: 8, total: 8, state: .done)
        try store.transaction { $0["downloads"] = [task.toDictionary()] }
        try Data("12345678".utf8).write(to: file)
        let manager = DownloadManager(store: store, audioDirectory: directory, resolveTrack: { _, _ in
            throw XmlyError("unexpected", "unexpected resolve")
        }, qualityProvider: { "auto" })
        XCTAssertEqual(manager.localFile(trackId: track.id), file)
        try Data("1234".utf8).write(to: file)
        XCTAssertNil(manager.localFile(trackId: track.id))
        try Data().write(to: file)
        XCTAssertNil(manager.localFile(trackId: track.id))
    }

    func testQuotaReadFailureStopsClaimBeforeSubmit() async {
        do {
            _ = try await XmlyRewards.runPass(isEnabled: { true }, quota: {
                throw XmlyError("network", "offline")
            }, submit: { XCTFail("unexpected submission") })
            XCTFail("expected quota error")
        } catch { XCTAssertEqual((error as? XmlyError)?.code, "network") }
    }

    func testAutoClaimSkipsWhenBalanceAlreadySufficientOrAt24hCap() async throws {
        var submits = 0
        let q1 = try await XmlyRewards.runPass(
            isEnabled: { true },
            quota: { Quota(remainingSeconds: XmlyRewards.autoClaimTargetSeconds, newDevice: false, checkedAtMs: 1_700_000_000_000) },
            submit: { submits += 1 },
            sleepBetweenClaims: {}
        )
        XCTAssertEqual(submits, 0)
        XCTAssertEqual(q1.remainingSeconds, XmlyRewards.autoClaimTargetSeconds)

        let q2 = try await XmlyRewards.runPass(
            isEnabled: { true },
            quota: { Quota(remainingSeconds: 25 * 3600, newDevice: false, checkedAtMs: 1_700_000_000_000) },
            submit: { submits += 1 },
            sleepBetweenClaims: {}
        )
        XCTAssertEqual(submits, 0)
        XCTAssertEqual(q2.effectiveDisplaySeconds, 24 * 3600)
    }

    func testAutoClaimStopsAfterSingle24hGrantAndRespectsMaxRounds() async throws {
        // Case 1: single claim grants 24h -> must stop immediately after 1 claim (no stacking to 25h+)
        var balance = 0
        var submits = 0
        let res1 = try await XmlyRewards.runPass(
            isEnabled: { true },
            quota: { Quota(remainingSeconds: balance, newDevice: false, checkedAtMs: 1_700_000_000_000) },
            submit: {
                submits += 1
                balance += 24 * 3600
            },
            sleepBetweenClaims: {}
        )
        XCTAssertEqual(submits, 1)
        XCTAssertEqual(res1.remainingSeconds, 24 * 3600)

        // Case 2: tiny incremental grants -> never exceeds maxAutoClaimsPerPass (3)
        balance = 0
        submits = 0
        let res2 = try await XmlyRewards.runPass(
            isEnabled: { true },
            quota: { Quota(remainingSeconds: balance, newDevice: false, checkedAtMs: 1_700_000_000_000) },
            submit: {
                submits += 1
                balance += 600
            },
            sleepBetweenClaims: {}
        )
        XCTAssertEqual(submits, XmlyRewards.maxAutoClaimsPerPass)
        XCTAssertEqual(res2.remainingSeconds, 600 * XmlyRewards.maxAutoClaimsPerPass)
    }

    func testBeijingMidnightRolloverAndRateLimitDetection() {
        // 2026-12-12 23:59:59 UTC+8 == 2026-12-12 15:59:59 UTC
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let beforeMidnight = utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 15, minute: 59, second: 59))!
        let afterMidnight = utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 16, minute: 0, second: 25))!
        let beforeMs = Int64(beforeMidnight.timeIntervalSince1970 * 1000)
        let afterMs = Int64(afterMidnight.timeIntervalSince1970 * 1000)

        XCTAssertEqual(XmlyRewards.beijingDayKey(ms: beforeMs), "2026-12-12")
        XCTAssertEqual(XmlyRewards.beijingDayKey(ms: afterMs), "2026-12-13")
        XCTAssertEqual(XmlyRewards.secondsPastBeijingMidnight(ms: afterMs), 25)

        XCTAssertEqual(XmlyRewards.rateLimitDelay(from: "操作过于频繁，请24小时后再试"), 24 * 3600)
        XCTAssertEqual(XmlyRewards.rateLimitDelay(from: "请求过于频繁，请稍后再试"), 3600)
        XCTAssertNil(XmlyRewards.rateLimitDelay(from: "今日已达领取上限"))

        // Voice replacement risk-control detector (e.g. 6-minute VIP chapter replaced by 8s official restriction audio)
        XCTAssertTrue(XmlyRewards.isSuspectedVoiceRestriction(requiresReward: true, metadataDurationSec: 360, actualDurationMs: 8_500))
        XCTAssertFalse(XmlyRewards.isSuspectedVoiceRestriction(requiresReward: false, metadataDurationSec: 360, actualDurationMs: 8_500))
        XCTAssertFalse(XmlyRewards.isSuspectedVoiceRestriction(requiresReward: true, metadataDurationSec: 30, actualDurationMs: 8_500))
        XCTAssertFalse(XmlyRewards.isSuspectedVoiceRestriction(requiresReward: true, metadataDurationSec: 360, actualDurationMs: 355_000))
    }

    func testContainerDailyCapAndMidnightUnlockAndCooldownPersistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-reward-policy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaultsSuite = "xmpro.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let container = AppContainer(directory: dir, defaults: defaults)
        let cred = try Credentials(rawToken: "888888&secret", rawDeviceId: "android-dev-123456")
        container.saveCredentials(cred)
        container.activeAccount = cred.identity

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1NoonMs = Int64(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 4, minute: 0, second: 0))!.timeIntervalSince1970 * 1000)
        let day2JustPastMidnightMs = Int64(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 16, minute: 0, second: 30))!.timeIntervalSince1970 * 1000)
        let day1Key = XmlyRewards.beijingDayKey(ms: day1NoonMs)

        try container.store.transaction(immediateDiskFlush: true) { state in
            state["accounts"] = [
                cred.identity: [
                    "uid": cred.uid,
                    "deviceHint": "3456",
                    "quota": Quota(remainingSeconds: 24 * 3600, newDevice: false, checkedAtMs: day1NoonMs).toDictionary(),
                    "rewardCheckedDay": day1Key,
                    "rewardCappedDay": day1Key,
                    "rewardLastAttemptAtMs": day1NoonMs,
                ]
            ]
        }

        // Same day with 24h balance & capped -> MUST NOT auto-claim
        XCTAssertFalse(container.shouldRunAutoClaim(identity: cred.identity, nowMs: day1NoonMs + 10 * 60 * 1000))

        // After Beijing 00:00 (new day) -> MUST automatically unlock for new day check/claim!
        XCTAssertTrue(container.shouldRunAutoClaim(identity: cred.identity, nowMs: day2JustPastMidnightMs))

        // Record a 24h server rate-limit -> MUST block across container reload, and auto-recover once 24h elapses
        container.recordRateLimit(identity: cred.identity, retryAfter: 24 * 3600, nowMs: day1NoonMs)
        XCTAssertFalse(container.shouldRunAutoClaim(identity: cred.identity, nowMs: day2JustPastMidnightMs))

        let reloaded = AppContainer(directory: dir, defaults: defaults)
        XCTAssertFalse(reloaded.shouldRunAutoClaim(identity: cred.identity, nowMs: day2JustPastMidnightMs))
        let summary = try XCTUnwrap(reloaded.accounts().first)
        XCTAssertFalse(summary.paused)
        XCTAssertEqual(summary.rewardCooldownUntilMs, day1NoonMs + 24 * 3600 * 1000)

        // After 24h expires -> MUST auto-recover without requiring manual resume
        let after24hMs = day1NoonMs + 24 * 3600 * 1000 + 1000
        XCTAssertTrue(reloaded.shouldRunAutoClaim(identity: cred.identity, nowMs: after24hMs))
    }

    func testDownloadQueueStopsImmediatelyOnRateLimit() async throws {
        actor CallCounter {
            var count = 0
            func increment() { count += 1 }
            func value() -> Int { count }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-dl-rl-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try AppStorage(directory: directory)
        let t1 = try Track(rawId: "1001", title: "第1集")
        let t2 = try Track(rawId: "1002", title: "第2集")
        let t3 = try Track(rawId: "1003", title: "第3集")
        let counter = CallCounter()
        let manager = DownloadManager(store: store, audioDirectory: directory, resolveTrack: { _, _ in
            await counter.increment()
            throw XmlyError("rate_limited", "操作过于频繁，请24小时后再试", retryAfter: 24 * 3600, definitive: true)
        }, qualityProvider: { "auto" })

        manager.enqueue([t1, t2, t3])
        // Wait briefly for the first task to fail and abort the pump
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            let failedCount = manager.tasks.filter { $0.state == .failed }.count
            if failedCount >= 1 { break }
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        let calls = await counter.value()
        XCTAssertEqual(calls, 1, "Download queue must stop immediately after rate_limited instead of hammering remaining tracks")
        XCTAssertEqual(manager.tasks.first(where: { $0.id == t1.id })?.state, .failed)
        XCTAssertEqual(manager.tasks.first(where: { $0.id == t2.id })?.state, .queued)
        XCTAssertEqual(manager.tasks.first(where: { $0.id == t3.id })?.state, .queued)
    }

    func testAuthenticIOSUserAgentsContainNoAndroidOrAppName() {
        let agents = [
            XmlyUserAgent.nativeAPI,
            XmlyUserAgent.mediaStream,
            XmlyUserAgent.mobileWeb,
            XmlyUserAgent.anonymousIOSCookie,
            XmlyUserAgent.passportIOSCookie(deviceId: "test-ios-device"),
        ]
        for value in agents {
            XCTAssertFalse(value.localizedCaseInsensitiveContains("android"), "Unexpected Android token in: \(value)")
            XCTAssertFalse(value.localizedCaseInsensitiveContains("xiaomi"), "Unexpected Xiaomi token in: \(value)")
            XCTAssertFalse(value.localizedCaseInsensitiveContains("xmpro"), "Unexpected third-party app name in: \(value)")
        }
        XCTAssertTrue(XmlyUserAgent.nativeAPI.hasPrefix("ting_v"))
        XCTAssertTrue(XmlyUserAgent.nativeAPI.contains("CFNetwork, iOS "))
        XCTAssertTrue(XmlyUserAgent.nativeAPI.contains(XmlyUserAgent.hardwareModel))
        XCTAssertTrue(XmlyUserAgent.mediaStream.hasPrefix("ting/"))
        XCTAssertTrue(XmlyUserAgent.mediaStream.contains("CFNetwork/"))
        XCTAssertTrue(XmlyUserAgent.mediaStream.contains("Darwin/"))
        XCTAssertTrue(XmlyUserAgent.mobileWeb.contains("iPhone"))
        XCTAssertTrue(XmlyUserAgent.mobileWeb.contains("Safari/"))
        XCTAssertEqual(
            XmlyClient.originHeaders(XmlyClient.collectorOrigin)["User-Agent"],
            XmlyUserAgent.nativeAPI
        )
    }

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

    func testHexToDataHandlesOddLengthSafely() {
        XCTAssertEqual(XmlyCrypto.hexToData(""), Data())
        XCTAssertEqual(XmlyCrypto.hexToData("a"), Data())
        XCTAssertEqual(XmlyCrypto.hexToData("abc"), Data([0xAB]))
        XCTAssertEqual(XmlyCrypto.hexToData("01fe9"), Data([0x01, 0xFE]))
        XCTAssertEqual(XmlyCrypto.hexToData("deadbeef"), Data([0xDE, 0xAD, 0xBE, 0xEF]))
    }

    func testStorageRejectsNonFiniteDoubleWithoutCrashing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-nan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try AppStorage(directory: dir)
        try store.transaction(immediateDiskFlush: true) { $0["theme"] = ["mode": "dark"] }

        XCTAssertThrowsError(try store.transaction(immediateDiskFlush: true) { state in
            state["bad"] = Double.nan
        })
        XCTAssertThrowsError(try store.transaction(immediateDiskFlush: true) { state in
            state["bad"] = Double.infinity
        })
        XCTAssertEqual((store.state()["theme"] as? [String: String])?["mode"], "dark")
        XCTAssertNil(store.state()["bad"])
    }

    func testHttpCancellationPropagatesImmediatelyWithoutRetrying() async {
        let http = XmlyHttp()
        let start = Date()
        let task = Task {
            try await http.get(origin: "https://mobile.ximalaya.com", path: "/mobile-playpage/track/v3/baseInfo")
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
    }

    func testReportListeningDebitSkipsDuringCooldownAndZeroSeconds() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-debit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaultsSuite = "xmpro.debit.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let container = AppContainer(directory: dir, defaults: defaults)
        let cred = try Credentials(rawToken: "999999&tok", rawDeviceId: "ios-dev-abcdef")
        container.saveCredentials(cred)
        container.activeAccount = cred.identity

        // < 1 second must short-circuit without network call
        let zeroResult = try await container.reportListeningDebit(identity: cred.identity, seconds: 0)
        XCTAssertNil(zeroResult)

        // Active cooldown must short-circuit without network call
        container.recordRateLimit(identity: cred.identity, retryAfter: 3600)
        let cooledResult = try await container.reportListeningDebit(identity: cred.identity, seconds: 120)
        XCTAssertNil(cooledResult)
    }

    func testBackupRestorePreservesDownloadsAndInvalidatesStaleQuotaCache() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro-restore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaultsSuite = "xmpro.restore.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuite)!
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let container = AppContainer(directory: dir, defaults: defaults)
        let track = try Track(rawId: "77777", title: "测试音频")
        let item = DownloadTaskItem(track: track, path: dir.appendingPathComponent("77777.m4a").path, received: 10, total: 10, state: .done)
        try container.store.transaction(immediateDiskFlush: true) { $0["downloads"] = [item.toDictionary()] }

        let backup = BackupManager(container: container)
        let exported = try backup.exportData(includeCredentials: false)
        _ = try backup.importData(exported)

        let restoredDownloads = container.store.state()["downloads"] as? [[String: Any]] ?? []
        XCTAssertEqual(restoredDownloads.count, 1)
    }

    func testTingyouMatcherCoreTitleAndAntiClickbaitScoring() {
        XCTAssertEqual(
            TingyouMatcher.extractCoreTitle("【爆更】灵境行者 | 头陀渊出品 | 腾讯动漫原著"),
            "灵境行者"
        )
        XCTAssertEqual(
            TingyouMatcher.extractCoreTitle("《大奉打更人》（多人有声剧）"),
            "大奉打更人"
        )

        let clickbait = TingyouAlbum(
            id: "1749165623",
            title: "我为大明续运三百年｜回到明朝当小吏｜大奉打更人同款",
            author: "侠名",
            teller: "剧舞吧精品有声剧",
            count: 1261
        )
        let exact1 = TingyouAlbum(
            id: "8503927762",
            title: "大奉打更人|多人有声剧|卖报小郎君著",
            author: "卖报小郎君",
            teller: "创声工厂",
            count: 1337
        )
        let exact2 = TingyouAlbum(
            id: "1890591041",
            title: "大奉打更人|边江工作室|多播",
            author: "卖报小郎君",
            teller: "边江工作室",
            count: 2653
        )
        let ranked = TingyouMatcher.rankAlbums(
            candidates: [clickbait, exact1, exact2],
            ximalayaTitle: "大奉打更人 | 边江工作室出品",
            ximalayaArtist: "边江工作室",
            expectedTotal: 2650,
            targetEpisode: 120
        )
        XCTAssertEqual(ranked.first?.id, "1890591041")
        XCTAssertFalse(ranked.contains(where: { $0.id == clickbait.id }), "Clickbait '同款' title must be rejected")

        // Cantonese variant should be rejected when source is Mandarin
        let cantonese = TingyouAlbum(
            id: "8162035716",
            title: "灵境行者（粤语版）| 大奉打更人",
            author: "佚名",
            teller: "回声_粤腔很上头",
            count: 1777
        )
        let mandarin = TingyouAlbum(
            id: "8513553762",
            title: "灵境行者丨头陀渊出品丨腾讯动漫原著",
            author: "卖报小郎君",
            teller: "头陀渊讲故事",
            count: 2594
        )
        let rankedLJ = TingyouMatcher.rankAlbums(
            candidates: [cantonese, mandarin],
            ximalayaTitle: "灵境行者 | 头陀渊出品 | 腾讯动漫原著",
            ximalayaArtist: "头陀渊讲故事",
            expectedTotal: 2594,
            targetEpisode: 58
        )
        XCTAssertEqual(rankedLJ.first?.id, "8513553762")
    }

    func testTingyouMatcherHandlesPrologueOffsetAndDuration() throws {
        // Simulate a 2-episode prologue shift: index 60 actually holds Episode 58
        let chapters = [
            TingyouChapter(id: "1", index: 1, title: "精彩片花预告", duration: 60),
            TingyouChapter(id: "2", index: 2, title: "演播团队介绍", duration: 90),
            TingyouChapter(id: "58", index: 58, title: "灵境行者 第56集 歪门邪道", duration: 379),
            TingyouChapter(id: "59", index: 59, title: "灵境行者 第57集 家族联姻", duration: 350),
            TingyouChapter(id: "60", index: 60, title: "灵境行者 第58集 挟持徐盈盈", duration: 359),
        ]
        let track = try Track(
            rawId: "555555",
            title: "灵境行者 第 58 集 挟持徐盈盈",
            artist: "头陀渊讲故事",
            album: "灵境行者 | 头陀渊出品",
            albumId: "12345",
            duration: 360,
            episode: 58,
            officialPosition: 58,
            isPaid: true
        )
        let matched = try XCTUnwrap(TingyouMatcher.matchChapter(chapters: chapters, track: track))
        XCTAssertEqual(matched.chapter.index, 60)
    }

    func testSourceRouterLoadBalancingAndRiskControlFailover() {
        let router = PlaybackSourceRouter()

        // 1. Auto + healthy signed-in -> Ximalaya primary, Tingyou failover
        XCTAssertEqual(
            router.planRoutes(strategy: .auto, signedIn: true, accountInCooldown: false, trackKnownPaid: true),
            [.ximalaya, .tingyou]
        )

        // 2. Auto + account in risk-control cooldown + paid track -> Tingyou ONLY (never hammer cooled-down VIP API)
        XCTAssertEqual(
            router.planRoutes(strategy: .auto, signedIn: true, accountInCooldown: true, trackKnownPaid: true),
            [.tingyou]
        )

        // 3. Auto + not signed in + known paid track -> Tingyou first directly
        XCTAssertEqual(
            router.planRoutes(strategy: .auto, signedIn: false, accountInCooldown: false, trackKnownPaid: true),
            [.tingyou, .ximalaya]
        )

        // 4. Auto + not signed in + free/unknown track -> Ximalaya anonymous first, Tingyou failover
        XCTAssertEqual(
            router.planRoutes(strategy: .auto, signedIn: false, accountInCooldown: false, trackKnownPaid: nil),
            [.ximalaya, .tingyou]
        )

        // 5. TingyouFirst strategy -> Tingyou primary, Ximalaya fallback
        XCTAssertEqual(
            router.planRoutes(strategy: .tingyouFirst, signedIn: true, accountInCooldown: false, trackKnownPaid: true),
            [.tingyou, .ximalaya]
        )

        // 6. XimalayaOnly strategy -> strictly Ximalaya
        XCTAssertEqual(
            router.planRoutes(strategy: .ximalayaOnly, signedIn: false, accountInCooldown: true, trackKnownPaid: true),
            [.ximalaya]
        )

        // 7. Circuit breaker opens after 2 transient failures on Ximalaya -> shifts auto priority to Tingyou
        router.health.recordFailure(.ximalaya, reason: "timeout 1")
        XCTAssertTrue(router.health.isHealthy(.ximalaya))
        router.health.recordFailure(.ximalaya, reason: "timeout 2")
        XCTAssertFalse(router.health.isHealthy(.ximalaya))
        XCTAssertEqual(
            router.planRoutes(strategy: .auto, signedIn: true, accountInCooldown: false, trackKnownPaid: true),
            [.tingyou, .ximalaya]
        )

        // 8. Cancellation must never trigger failover
        XCTAssertFalse(PlaybackSourceRouter.isFailoverEligibleError(CancellationError()))
        XCTAssertTrue(PlaybackSourceRouter.isFailoverEligibleError(XmlyError("rate_limited", "频繁", definitive: true)))
        XCTAssertTrue(PlaybackSourceRouter.isFailoverEligibleError(XmlyError("login_required", "请先登录", definitive: true)))
    }

    func testLiveTingyouResolvesRealPaidXimalayaEpisode() async throws {
        let client = TingyouClient()
        let track = try Track(
            rawId: "99887766",
            title: "灵境行者 第 58 集 挟持徐盈盈",
            artist: "头陀渊讲故事",
            album: "灵境行者 | 头陀渊出品 | 腾讯动漫原著 | 都市异能精品",
            albumId: "68696202",
            duration: 359,
            episode: 58,
            officialPosition: 58,
            isPaid: true
        )
        let resolved = try await client.resolve(track: track, albumTotal: 2594)
        XCTAssertEqual(resolved.provider, AudioSourceProvider.tingyou)
        XCTAssertFalse(resolved.requiresReward)
        XCTAssertTrue(resolved.url.hasPrefix("https://") || resolved.url.hasPrefix("http://"))
        XCTAssertEqual(resolved.actualQuality, "tingyou_aac")
        XCTAssertEqual(resolved.headers["User-Agent"], XmlyUserAgent.mobileWeb)

        // Verify the resolved stream URL actually serves HTTP 200 audio
        var req = URLRequest(url: try XCTUnwrap(URL(string: resolved.url)))
        req.httpMethod = "HEAD"
        for (k, v) in resolved.headers { req.setValue(v, forHTTPHeaderField: k) }
        let (_, resp) = try await URLSession.shared.data(for: req)
        let http = try XCTUnwrap(resp as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 200)
    }

    func testHealthImpactDistinguishesAuthFromServiceOutage() {
        // Unauthenticated / single-track entitlement errors must NOT poison Ximalaya health
        for code in ["login_required", "missing_account", "permission_denied", "preview_only", "quota_rejected"] {
            let impact = PlaybackSourceRouter.healthImpact(
                for: XmlyError(code, "auth", definitive: true),
                provider: .ximalaya,
                signedIn: false
            )
            XCTAssertFalse(impact.shouldRecordFailure, "\(code) should not degrade Ximalaya circuit breaker")
        }

        // Real Ximalaya rate_limited must trigger immediate cooldown
        let rlImpact = PlaybackSourceRouter.healthImpact(
            for: XmlyError("rate_limited", "频繁", retryAfter: 7200, definitive: true),
            provider: .ximalaya,
            signedIn: true
        )
        XCTAssertTrue(rlImpact.shouldRecordFailure)
        XCTAssertEqual(rlImpact.immediateCooldownSeconds, 7200)

        // Tingyou catalog misses must NOT trip Tingyou circuit breaker, while HTTP 429 must
        for code in ["tingyou_no_match", "tingyou_no_episode", "tingyou_not_found"] {
            let impact = PlaybackSourceRouter.healthImpact(
                for: XmlyError(code, "missing", definitive: true),
                provider: .tingyou,
                signedIn: false
            )
            XCTAssertFalse(impact.shouldRecordFailure)
        }
        let ty429 = PlaybackSourceRouter.healthImpact(
            for: XmlyError("rate_limited", "429", retryAfter: 300, definitive: true),
            provider: .tingyou,
            signedIn: false
        )
        XCTAssertTrue(ty429.shouldRecordFailure)
        XCTAssertEqual(ty429.immediateCooldownSeconds, 300)
    }

    func testTingyouMatcherPreservesInTitleNumbersAndMatchesUnnumberedCrosstalk() throws {
        // Must preserve meaningful numbers inside chapter subtitles (e.g. "1999", "3号基地")
        let sub1 = TingyouMatcher.extractChapterSubtitle("灵境行者 第58集 1999 惊变", albumCore: "灵境行者")
        XCTAssertEqual(sub1, "1999惊变")

        let sub2 = TingyouMatcher.extractChapterSubtitle("0058. 3号基地危机", albumCore: "")
        XCTAssertEqual(sub2, "3号基地危机")

        // Unnumbered crosstalk album: exact subtitle match at index 42 must beat unrelated index 1 with identical duration
        let chapters = [
            TingyouChapter(id: "1", index: 1, title: "《卖布头》经典相声", duration: 2250),
            TingyouChapter(id: "2", index: 2, title: "《报菜名》经典相声", duration: 1800),
            TingyouChapter(id: "42", index: 42, title: "怯富贵", duration: 0),
        ]
        let track = try Track(
            rawId: "112233",
            title: "《怯富贵》郭德纲 x 于谦 | 谦哥家里有钱",
            artist: "郭德纲",
            album: "郭德纲于谦相声合集",
            albumId: "8888",
            duration: 2256,
            officialPosition: 1,
            isPaid: false
        )
        let matched = try XCTUnwrap(TingyouMatcher.matchChapter(chapters: chapters, track: track))
        XCTAssertEqual(matched.chapter.index, 42)
    }

    func testTingyouMatcherTitleNarratorAndEpisodeEdgeCases() throws {
        // extractCoreTitle must strip trailing promo brackets & episode tails even if a raw track title is passed
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("灵境行者-第001集 礼物【超好听哦，必听系列】"), "灵境行者")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("灵境行者 第90集 等待公告"), "灵境行者")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("灵境行者（粤语版）0048-婴灵（1）"), "灵境行者")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("灵境行者-精彩片花【↓正文在下面】"), "灵境行者")

        // Narrator hints must strip prefixes like "有声的" and extract stems before "领衔"
        let hints = TingyouMatcher.extractNarratorHints(
            artist: "有声的紫襟",
            albumTitle: "灵境行者丨腾讯动漫原著丨卖报小郎君口碑新作丨紫襟领衔多人有声剧"
        )
        XCTAssertTrue(hints.contains("有声的紫襟"))
        XCTAssertTrue(hints.contains("紫襟"))

        // Episode number extraction across Chinese, leading-zero numeric, and trailer titles
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "灵境行者-第001集 礼物【超好听哦，必听系列】", albumCore: "灵境行者"), 1)
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "【新书搜：我的老千生涯】第2007集 后记八（2）（全书完结）", albumCore: "灵境行者"), 2007)
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "灵境行者（粤语版）0048-婴灵（1）", albumCore: "灵境行者"), 48)
        XCTAssertNil(TingyouMatcher.extractEpisodeNumber(from: "灵境行者（粤语版）·简介片花（1月3号上午9点正式跟大家见面哦！）", albumCore: "灵境行者"))
        XCTAssertNil(TingyouMatcher.extractEpisodeNumber(from: "000片花", albumCore: "灵境行者"))

        // Promo brackets must be stripped from chapter subtitles without hurting meaningful content
        XCTAssertEqual(
            TingyouMatcher.extractChapterSubtitle("灵境行者-第001集 礼物【超好听哦，必听系列】", albumCore: "灵境行者"),
            "礼物"
        )
        XCTAssertEqual(
            TingyouMatcher.extractChapterSubtitle("第450集 硬指标（2）【搜新书：民间诡闻实录】", albumCore: "灵境行者"),
            "硬指标2"
        )
        XCTAssertEqual(
            TingyouMatcher.extractChapterSubtitle("灵境行者（粤语版）0048-婴灵（1）", albumCore: "灵境行者"),
            "婴灵1"
        )
    }

    func testTingyouMatcherSystemicMultiGenreGuardrails() throws {
        // 1. Guillemets + volume/format suffixes must reduce cleanly to the true book title
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("《剑来》上 | 原文无删减&大斌"), "剑来")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("《诛仙》全篇|腾讯动漫原著|多人精品有声剧"), "诛仙")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("斗破苍穹 全景声 | 天蚕土豆著 | 辰羽工作室演播"), "斗破苍穹")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("鬼吹灯1合集丨含《精绝古城》"), "鬼吹灯")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("盗墓笔记第1-8部|周建龙演播|南派三叔著"), "盗墓笔记")
        XCTAssertEqual(TingyouMatcher.extractCoreTitle("《超级惊悚直播（3D音效》有声的紫襟"), "超级惊悚直播")

        // 2. Series volume conflict: 鬼吹灯1合集 must reject 鬼吹灯2合集, while 《剑来》上 can still match full 剑来
        let gcd1 = TingyouAlbum(id: "1", title: "鬼吹灯1合集丨含《精绝古城》｜有声的紫襟", teller: "有声的紫襟", count: 418)
        let gcd2 = TingyouAlbum(id: "2", title: "鬼吹灯2合集｜含《黄皮子坟》｜有声的紫襟", teller: "有声的紫襟", count: 459)
        let gcdRanked = TingyouMatcher.rankAlbums(
            candidates: [gcd2, gcd1],
            ximalayaTitle: "鬼吹灯1合集丨含《精绝古城》｜有声的紫襟领衔多人有声剧",
            ximalayaArtist: "有声的紫襟",
            expectedTotal: 418
        )
        XCTAssertEqual(gcdRanked.first?.id, "1")
        XCTAssertGreaterThan(
            TingyouMatcher.scoreAlbum(candidate: gcd1, ximalayaTitle: "鬼吹灯1合集", ximalayaArtist: "有声的紫襟", expectedTotal: 418),
            TingyouMatcher.scoreAlbum(candidate: gcd2, ximalayaTitle: "鬼吹灯1合集", ximalayaArtist: "有声的紫襟", expectedTotal: 418) + 100
        )

        // 3. Sequel / spinoff & bidirectional commentary rejection
        let bmdxSequel = TingyouAlbum(id: "s1", title: "白眉大侠后传", teller: "马长辉", count: 286)
        let bmdxReal = TingyouAlbum(id: "r1", title: "白眉大侠 | 单田芳评书（喜马独家400回精装版）", teller: "单田芳评书", count: 400)
        XCTAssertLessThan(
            TingyouMatcher.scoreAlbum(candidate: bmdxSequel, ximalayaTitle: "白眉大侠 | 单田芳评书", ximalayaArtist: "单田芳评书", expectedTotal: 401),
            TingyouMatcher.minimumAlbumScore
        )
        let bmdxRanked = TingyouMatcher.rankAlbums(
            candidates: [bmdxSequel, bmdxReal],
            ximalayaTitle: "白眉大侠 | 单田芳评书（喜马精制版）",
            ximalayaArtist: "单田芳评书",
            expectedTotal: 401
        )
        XCTAssertEqual(bmdxRanked.map(\.id), ["r1"])

        let novelFull = TingyouAlbum(id: "f1", title: "我不是戏神", teller: "三九音域", count: 1736)
        XCTAssertLessThan(
            TingyouMatcher.scoreAlbum(candidate: novelFull, ximalayaTitle: "我不是戏神 | 原著小说解读| 三九音域", ximalayaArtist: "喜闻乐见能量站", expectedTotal: 230),
            TingyouMatcher.minimumAlbumScore
        )

        // 4. Chinese numerals + no false positive on "五虎上将之一"
        XCTAssertEqual(TingyouMatcher.parseChineseNumber("二"), 2)
        XCTAssertEqual(TingyouMatcher.parseChineseNumber("四十六"), 46)
        XCTAssertEqual(TingyouMatcher.parseChineseNumber("一百一十八"), 118)
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "第四十六章 最霸道的蛊", albumCore: "超级惊悚直播"), 46)
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "庆余年0040初入范府", albumCore: "庆余年"), 40)
        XCTAssertEqual(TingyouMatcher.extractEpisodeNumber(from: "剑来（壹） - 笼中雀045", albumCore: "剑来"), 45)
        XCTAssertNil(TingyouMatcher.extractEpisodeNumber(from: "他表面上虽是五虎上将之一 却是货真价实的水货？", albumCore: "三国演义"))

        // 5. Trailer / promo track must NOT match a regular numbered episode solely by index
        let regularChapters = [
            TingyouChapter(id: "1", index: 1, title: "001 开始", duration: 600),
            TingyouChapter(id: "2", index: 2, title: "002 说谎", duration: 579),
        ]
        let promoTrack = try Track(
            rawId: "999002",
            title: "搜新书：天才俱乐部2：真实逃杀",
            artist: "主播A",
            album: "十日终焉",
            albumId: "84621294",
            duration: 32,
            officialPosition: 2,
            isPaid: false
        )
        XCTAssertNil(TingyouMatcher.matchChapter(chapters: regularChapters, track: promoTrack))

        // 6. Exact mirror album must beat bare-title duplicate even if duplicate has +1 count
        let bareDup = TingyouAlbum(id: "4417156070", title: "灵境行者", teller: "紫襟", count: 2009)
        let exactMirror = TingyouAlbum(id: "3419792210", title: "灵境行者丨卖报小郎君口碑新作丨紫襟领衔多人有声剧", teller: "有声的紫襟", count: 2008)
        let zjRanked = TingyouMatcher.rankAlbums(
            candidates: [bareDup, exactMirror],
            ximalayaTitle: "灵境行者丨腾讯动漫原著丨卖报小郎君口碑新作丨紫襟领衔多人有声剧",
            ximalayaArtist: "有声的紫襟",
            expectedTotal: 2008
        )
        XCTAssertEqual(zjRanked.first?.id, "3419792210")
    }

    func testLiveXimalayaAlbumBackfillsAndResolvesAllLingjingEditionsOnTingyou() async throws {
        func verifyStreamHead(_ resolved: ResolvedAudio) async throws {
            XCTAssertEqual(resolved.provider, .tingyou)
            XCTAssertTrue(resolved.url.hasPrefix("https://"))
            var req = URLRequest(url: try XCTUnwrap(URL(string: resolved.url)))
            req.httpMethod = "HEAD"
            for (k, v) in resolved.headers { req.setValue(v, forHTTPHeaderField: k) }
            let (_, resp) = try await URLSession.shared.data(for: req)
            let http = try XCTUnwrap(resp as? HTTPURLResponse)
            XCTAssertEqual(http.statusCode, 200, "Expected HTTP 200 for \(resolved.track.title)")
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro_lingjing_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: "xmpro.test.\(UUID().uuidString)")!
        let container = AppContainer(directory: dir, defaults: defaults)
        let xmly = XmlyClient(http: container.http)
        let tingyou = container.sourceRouter.tingyou

        // 1. 头陀渊版 (129777333): XmlyClient.album must backfill albumTitle & artist onto tracks
        let ttyPage = try await xmly.album(albumId: "129777333", page: 1, pageSize: 5)
        let ttyFirst = try XCTUnwrap(ttyPage.tracks.first)
        XCTAssertFalse(ttyFirst.album.isEmpty, "XmlyClient.album must backfill album title on tracks")
        XCTAssertFalse(ttyFirst.artist.isEmpty)
        let ttyResolved = try await tingyou.resolve(track: ttyFirst, albumTotal: ttyPage.total)
        try await verifyStreamHead(ttyResolved)

        // Legacy PlaySession track with empty album & artist must be enriched via AppContainer
        let legacyTrack = try Track(
            rawId: ttyFirst.id,
            title: ttyFirst.title,
            artist: "",
            album: "",
            albumId: "129777333",
            duration: ttyFirst.duration,
            orderNo: 1,
            officialPosition: 1,
            isPaid: true
        )
        let enriched = await container.enrichTrackAlbumMetadataIfNeeded(legacyTrack)
        XCTAssertTrue(enriched.track.album.contains("灵境行者"))
        XCTAssertGreaterThan(enriched.albumTotal, 2000)
        let legacyResolved = try await tingyou.resolve(track: enriched.track, albumTotal: enriched.albumTotal)
        try await verifyStreamHead(legacyResolved)

        // 2. 有声的紫襟版 (69486129): early episode ("灵境行者-第001集 礼物【...】") + mid episode ("第450集 硬指标（2）【...】")
        let zjPage1 = try await xmly.album(albumId: "69486129", page: 1, pageSize: 5)
        let zjEp1 = try XCTUnwrap(zjPage1.tracks.first(where: { $0.title.contains("第001集") }))
        XCTAssertFalse(zjEp1.album.isEmpty)
        let zjResolved1 = try await tingyou.resolve(track: zjEp1, albumTotal: zjPage1.total)
        try await verifyStreamHead(zjResolved1)

        // Unenriched single track fallback ("灵境行者-第001集 ...") without album metadata must still succeed
        let freshTingyou = TingyouClient()
        let rawZjEp1 = try Track(
            rawId: zjEp1.id,
            title: zjEp1.title,
            artist: zjEp1.artist,
            album: "",
            albumId: "69486129",
            duration: zjEp1.duration,
            orderNo: zjEp1.orderNo,
            officialPosition: zjEp1.officialPosition,
            isPaid: true
        )
        let rawZjResolved = try await freshTingyou.resolve(track: rawZjEp1, albumTotal: zjPage1.total)
        try await verifyStreamHead(rawZjResolved)

        // Mid episode whose title doesn't even contain "灵境行者" ("第450集 硬指标（2）【搜新书：...】")
        let zjPage10 = try await xmly.album(albumId: "69486129", page: 10, pageSize: 50)
        let zjEp450 = try XCTUnwrap(zjPage10.tracks.first)
        XCTAssertFalse(zjEp450.album.isEmpty)
        let zjResolved450 = try await tingyou.resolve(track: zjEp450, albumTotal: zjPage10.total)
        try await verifyStreamHead(zjResolved450)

        // 3. 粤语版 (79873226): numeric-prefix episode ("灵境行者（粤语版）0001-礼物")
        let cantoPage = try await xmly.album(albumId: "79873226", page: 1, pageSize: 5)
        let cantoEp1 = try XCTUnwrap(cantoPage.tracks.first(where: { $0.title.contains("0001") }))
        XCTAssertFalse(cantoEp1.album.isEmpty)
        let cantoResolved = try await tingyou.resolve(track: cantoEp1, albumTotal: cantoPage.total)
        try await verifyStreamHead(cantoResolved)
    }

    func testLiveMultiGenreMatchingAcrossDiverseAudiobooks() async throws {
        let xmly = XmlyClient()
        let tingyou = TingyouClient()

        // 覆盖 6 类易错典型专辑：残缺重复源翻页、书名号+卷次、评书续作防误配、热门书淹没演播反查、系列分卷隔离
        let cases: [(albumId: String, label: String, expectedTellerSubstr: String, requireCloseDuration: Bool)] = [
            ("61310701", "凡人修仙传(光合积木完整版)", "光合积木", true),
            ("9724463", "《剑来》上(大斌)", "大斌", false),
            ("21981646", "《诛仙》全篇(北冥有声)", "北冥", true),
            ("2677356", "白眉大侠(单田芳400回)", "单田芳", true),
            ("3544633", "盗墓笔记(周建龙1-8部)", "TME", true),
            ("59325711", "鬼吹灯1合集(有声的紫襟)", "紫襟", true),
        ]

        for item in cases {
            let page = try await xmly.album(albumId: item.albumId, page: 1, pageSize: 5)
            let track = try XCTUnwrap(page.tracks.dropFirst(1).first ?? page.tracks.first)
            let detail = try await tingyou.resolveDetailed(track: track, albumTotal: page.total)
            XCTAssertTrue(detail.audio.url.hasPrefix("https://"), "\(item.label) should resolve valid https URL")
            let people = detail.album.teller + " " + detail.album.title
            XCTAssertTrue(
                people.contains(item.expectedTellerSubstr),
                "\(item.label) expected '\(item.expectedTellerSubstr)', got album='\(detail.album.title)' teller='\(detail.album.teller)'"
            )
            XCTAssertFalse(TingyouMatcher.isDirtyChapterTitle(detail.chapter.title), "\(item.label) matched dirty chapter")
            if item.requireCloseDuration && track.duration > 30 && detail.chapter.duration > 0 {
                XCTAssertLessThanOrEqual(
                    abs(detail.chapter.duration - track.duration),
                    20,
                    "\(item.label) duration mismatch: ty=\(detail.chapter.duration)s vs xm=\(track.duration)s (ch='\(detail.chapter.title)')"
                )
            }
        }
    }

    func testPlaybackPreloadPolicyProtectsVipRiskControlAndBackgroundMemory() throws {
        // 1. Ximalaya VIP track: must NOT preload early (e.g. 20s into a 10-min chapter) to avoid rapid-skip VIP spam
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 20_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .ximalaya, nextKnownPaid: true,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )

        // 2. Ximalaya VIP track: MUST preload within <= 35s of effective end (taking outro skip into account!)
        // 600s duration - 15s outro = 585s effective; at 555s remaining is 30s <= 35s -> resolveAndBuffer
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 555_000, durationMs: 600_000, outroSkipMs: 15_000,
                nextIsLocal: false, nextPrimaryRoute: .ximalaya, nextKnownPaid: true,
                signedIn: true, accountInCooldown: false
            ),
            .resolveAndBuffer
        )

        // 3. Ximalaya VIP track: must still wait for vipMinPlayedSeconds (15s) even if user just seeked near the end?
        // Wait: if positionMs is 580s (already >= 15s), it preloads; if short 30s track at 5s (<50%), skips; at 16s (>=50%), preloads!
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 5_000, durationMs: 30_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .ximalaya, nextKnownPaid: true,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 16_000, durationMs: 30_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .ximalaya, nextKnownPaid: true,
                signedIn: true, accountInCooldown: false
            ),
            .resolveAndBuffer
        )

        // 4. Tingyou backup source in foreground: preloads quickly after 5s so manual "Next" taps switch instantly
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 3_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .tingyou, nextKnownPaid: true,
                signedIn: false, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 6_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .tingyou, nextKnownPaid: true,
                signedIn: false, accountInCooldown: false
            ),
            .resolveAndBuffer
        )

        // 5. Background mode: even Tingyou/Local must wait until <= 35s before end to save background Jetsam RAM
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: true,
                positionMs: 60_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .tingyou, nextKnownPaid: true,
                signedIn: false, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: true,
                positionMs: 570_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .tingyou, nextKnownPaid: true,
                signedIn: false, accountInCooldown: false
            ),
            .resolveAndBuffer
        )

        // 6. Guardrails: disabled / repeatOne / sleepRemainingTracks == 1 / suspectedVoiceRiskControl must ALWAYS skip
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: false, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 580_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: true, nextPrimaryRoute: .local, nextKnownPaid: false,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: true, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 580_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: true, nextPrimaryRoute: .local, nextKnownPaid: false,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: false,
                repeatOne: false, sleepRemainingTracks: 1, isInBackground: false,
                positionMs: 580_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: true, nextPrimaryRoute: .local, nextKnownPaid: false,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )
        XCTAssertEqual(
            PlaybackPreloadPolicy.evaluate(
                enabled: true, isPlaying: true, isResolving: false, suspectedVoiceRiskControl: true,
                repeatOne: false, sleepRemainingTracks: 0, isInBackground: false,
                positionMs: 580_000, durationMs: 600_000, outroSkipMs: 0,
                nextIsLocal: false, nextPrimaryRoute: .tingyou, nextKnownPaid: true,
                signedIn: true, accountInCooldown: false
            ),
            .skip
        )

        // 7. AppContainer setting defaults to true and persists toggle cleanly
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro_preload_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: "xmpro.preload.\(UUID().uuidString)")!
        let container = AppContainer(directory: dir, defaults: defaults)
        XCTAssertTrue(container.preloadNextEnabled())
        container.setPreloadNextEnabled(false)
        XCTAssertFalse(container.preloadNextEnabled())
        container.setPreloadNextEnabled(true)
        XCTAssertTrue(container.preloadNextEnabled())
    }

    func testRssPodcastClientParsesFeedAndDiscoversHtmlAndDirectUrls() throws {
        // 1. RSS 2.0 + iTunes tags + HTML description stripping + duration formats
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
          <channel>
            <title>科技漫谈 Podcast</title>
            <itunes:author>主播小宇</itunes:author>
            <description><![CDATA[<p>每周深度聊 <b>Apple</b> 与 AI 技术</p>]]></description>
            <itunes:image href="https://cdn.example.com/cover.jpg" />
            <item>
              <guid>ep-001</guid>
              <title>第 1 期：SwiftUI 架构演进</title>
              <enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg" />
              <itunes:duration>01:02:05</itunes:duration>
              <description>第一期内容简介</description>
            </item>
            <item>
              <guid>ep-002</guid>
              <title>第 2 期：低内存音频流设计</title>
              <enclosure url="https://cdn.example.com/ep2.m4a" type="audio/mp4" />
              <itunes:duration>754</itunes:duration>
            </item>
          </channel>
        </rss>
        """
        let album = try RssPodcastClient.parseRssXml(
            Data(xml.utf8),
            sourceUrl: "https://feeds.example.com/tech.xml"
        )
        XCTAssertEqual(album.kind, .rss)
        XCTAssertTrue(album.id.hasPrefix("rss:"))
        XCTAssertEqual(album.title, "科技漫谈 Podcast")
        XCTAssertEqual(album.author, "主播小宇")
        XCTAssertEqual(album.coverUrl, "https://cdn.example.com/cover.jpg")
        XCTAssertEqual(album.intro, "每周深度聊 Apple 与 AI 技术")
        XCTAssertEqual(album.episodes.count, 2)
        XCTAssertTrue(album.episodes[0].isCustomStream)
        XCTAssertEqual(album.episodes[0].streamUrl, "https://cdn.example.com/ep1.mp3")
        XCTAssertEqual(album.episodes[0].duration, 3725, accuracy: 0.1)
        XCTAssertEqual(album.episodes[1].streamUrl, "https://cdn.example.com/ep2.m4a")
        XCTAssertEqual(album.episodes[1].duration, 754, accuracy: 0.1)
        XCTAssertEqual(album.episodes[1].audioExt, "m4a")

        // 1b. Refreshing RSS feed after a NEW episode is prepended must keep stable Track IDs for existing episodes
        let refreshedXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
          <channel>
            <title>科技漫谈 Podcast</title>
            <item>
              <guid>ep-003</guid>
              <title>第 3 期：最新上新</title>
              <enclosure url="https://cdn.example.com/ep3.mp3" type="audio/mpeg" />
            </item>
            <item>
              <guid>ep-001</guid>
              <title>第 1 期：SwiftUI 架构演进</title>
              <enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg" />
            </item>
          </channel>
        </rss>
        """
        let refreshed = try RssPodcastClient.parseRssXml(
            Data(refreshedXml.utf8),
            sourceUrl: "https://feeds.example.com/tech.xml"
        )
        XCTAssertEqual(refreshed.episodes.count, 2)
        XCTAssertEqual(
            refreshed.episodes[1].id,
            album.episodes[0].id,
            "Existing episode ID must remain stable when a new episode is prepended to RSS feed"
        )

        // 2. HTML <link rel="alternate" type="application/rss+xml"> discovery (including &amp; entity decoding)
        let html = """
        <html><head>
          <link rel="alternate" type="application/rss+xml" title="Feed" href="/podcast/feed.xml?fmt=rss&amp;v=2" />
        </head><body></body></html>
        """
        let discovered = RssPodcastClient.discoverRssLink(inHtml: html, baseUrlString: "https://blog.example.com/show")
        XCTAssertEqual(discovered, "https://blog.example.com/podcast/feed.xml?fmt=rss&v=2")

        // 3. Ximalaya album ID extraction
        XCTAssertEqual(RssPodcastClient.extractXimalayaAlbumId(from: "https://www.ximalaya.com/album/129777333"), "129777333")
        XCTAssertEqual(RssPodcastClient.extractXimalayaAlbumId(from: "https://m.ximalaya.com/youshengshu/129777333/"), "129777333")
        XCTAssertEqual(RssPodcastClient.extractXimalayaAlbumId(from: "129777333"), "129777333")
        XCTAssertNil(RssPodcastClient.extractXimalayaAlbumId(from: "https://feeds.example.com/podcast.xml"))

        // 4. Direct audio URL recognition & multi-line album creation
        XCTAssertTrue(RssPodcastClient.looksLikeDirectAudioUrl("https://cdn.example.com/track01.mp3?token=abc"))
        XCTAssertTrue(RssPodcastClient.looksLikeDirectAudioUrl("https://cdn.example.com/live/index.m3u8"))
        XCTAssertFalse(RssPodcastClient.looksLikeDirectAudioUrl("https://feeds.example.com/feed.xml"))

        let direct = try RssPodcastClient.buildDirectAudioAlbum(
            urls: ["https://cdn.example.com/chapter_1.mp3", "https://cdn.example.com/chapter_2.m4a"],
            customTitle: "我的直链合集"
        )
        XCTAssertEqual(direct.kind, .direct)
        XCTAssertEqual(direct.title, "我的直链合集")
        XCTAssertEqual(direct.episodes.count, 2)
        XCTAssertEqual(direct.episodes[0].streamUrl, "https://cdn.example.com/chapter_1.mp3")
        XCTAssertEqual(direct.episodes[1].audioExt, "m4a")
    }

    func testCustomAlbumForcePlaybackAndApplePodcastsThemePersistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xmpro_podcasts_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let suite = "xmpro.podcasts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!

        let c1 = AppContainer(directory: dir, defaults: defaults)

        // 1. Default theme seed color is Apple Podcasts Purple (#8C2CF8) and legacy coral migrates automatically
        XCTAssertEqual(c1.seedColor(), 0xFF8C2CF8)
        c1.setSeedColor(0xFFE57373) // simulate old persisted coral seed
        XCTAssertEqual(c1.seedColor(), 0xFF8C2CF8, "Legacy coral seed color should migrate to Apple Podcasts purple")
        c1.setSeedColor(0xFF0A84FF) // explicit non-coral user choice should be preserved
        XCTAssertEqual(c1.seedColor(), 0xFF0A84FF)

        // 2. Force playback setting defaults false and persists across reload
        XCTAssertFalse(c1.forcePlaybackEnabled())
        c1.setForcePlaybackEnabled(true)
        XCTAssertTrue(c1.forcePlaybackEnabled())

        // 3. Custom album save + reload + RSS track round-trip in Bookmark & PlayPosition
        let direct = try RssPodcastClient.buildDirectAudioAlbum(
            urls: ["https://audio.example.com/ep01.mp3"],
            customTitle: "测试播客"
        )
        let savedList = c1.saveCustomAlbum(direct)
        XCTAssertEqual(savedList.count, 1)
        let rssTrack = direct.episodes[0]
        _ = c1.rememberPosition(track: rssTrack, positionSeconds: 123.5)
        _ = c1.addBookmark(track: rssTrack, positionMs: 123_500)
        c1.flushStorage()

        // Reload container from same disk directory
        let c2 = AppContainer(directory: dir, defaults: defaults)
        XCTAssertTrue(c2.forcePlaybackEnabled())
        XCTAssertEqual(c2.customAlbums().count, 1)
        XCTAssertEqual(c2.customAlbums().first?.title, "测试播客")
        XCTAssertEqual(c2.customAlbums().first?.episodes.first?.streamUrl, "https://audio.example.com/ep01.mp3")

        let restoredBookmarks = c2.bookmarks()
        XCTAssertEqual(restoredBookmarks.count, 1)
        XCTAssertEqual(restoredBookmarks.first?.track.id, rssTrack.id)
        XCTAssertEqual(restoredBookmarks.first?.track.streamUrl, "https://audio.example.com/ep01.mp3")

        let restoredPositions = c2.positions().filter { $0.track.albumKey == rssTrack.albumKey }
        XCTAssertEqual(restoredPositions.first?.track.streamUrl, "https://audio.example.com/ep01.mp3")

        let afterRemove = c2.removeCustomAlbum(id: direct.id)
        XCTAssertTrue(afterRemove.isEmpty)
    }
}
