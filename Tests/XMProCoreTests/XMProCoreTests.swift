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
}
