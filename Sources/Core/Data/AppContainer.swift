import Foundation

public final class AppContainer {
    public static let maxSkipSeconds = 180
    public static let defaultSkipSeconds = 15
    private static let maxPositionsPerAlbum = 3
    private static let maxPositionRows = 120

    public let dataDirectory: URL
    public let store: AppStorage
    public let credentials: SecureCredentials
    public let http: XmlyHttp
    public private(set) var downloads: DownloadManager!

    private let defaults: UserDefaults
    private let activeAccountKey = "xmpro.activeAccount"
    private let deviceIdKey = "xmpro.deviceId"

    public let deviceId: String

    public init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        let baseDir: URL
        if let directory {
            baseDir = directory
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            baseDir = docs.appendingPathComponent("xmpro", isDirectory: true)
        }
        self.dataDirectory = baseDir
        self.defaults = defaults
        self.store = (try? AppStorage(directory: baseDir)) ?? (try! AppStorage(directory: FileManager.default.temporaryDirectory.appendingPathComponent("xmpro_fallback")))
        self.credentials = SecureCredentials(directory: baseDir)
        self.http = XmlyHttp()

        if let saved = defaults.string(forKey: deviceIdKey), !saved.isEmpty {
            self.deviceId = saved
        } else {
            let created = XmlyCrypto.randomUUIDv4()
            defaults.set(created, forKey: deviceIdKey)
            self.deviceId = created
        }

        self.downloads = DownloadManager(
            store: store,
            audioDirectory: baseDir.appendingPathComponent("audio", isDirectory: true),
            resolveTrack: { [weak self] track, quality in
                guard let self else { throw XmlyError("closed", "应用未就绪") }
                return try await self.client(self.activeAccount).resolve(number: track.number, quality: quality)
            },
            qualityProvider: { [weak self] in
                self?.playbackQuality() ?? "auto"
            }
        )

        loadActiveAccount()
    }

    public func resetConnections() {
        http.resetConnections()
    }

    public func flushStorage() {
        store.flushNow()
    }

    public var activeAccount: String? {
        get { defaults.string(forKey: activeAccountKey) }
        set {
            if let newValue {
                defaults.set(newValue, forKey: activeAccountKey)
            } else {
                defaults.removeObject(forKey: activeAccountKey)
            }
        }
    }

    public func client(_ identity: String?) throws -> XmlyClient {
        guard let identity else {
            return XmlyClient(http: http)
        }
        guard let cred = credentials.load(identity) else {
            throw XmlyError("missing_account", "请先登录原账号")
        }
        return XmlyClient(http: http, credentials: cred)
    }

    public func client(credentials parsed: Credentials) -> XmlyClient {
        XmlyClient(http: http, credentials: parsed)
    }

    // MARK: - Accounts

    public func signIn(rawInput: String) async throws -> String {
        let parsed = try Credentials.parse(rawInput)
        return try await signIn(credentials: parsed, makePrimary: true)
    }

    public func signIn(result: LoginResult, makePrimary: Bool) async throws -> String {
        let identity = try await signIn(credentials: result.credentials, makePrimary: makePrimary)
        if !result.nickname.isEmpty || result.avatarUrl != nil || !result.mobile.isEmpty {
            try? store.transaction { state in
                var accounts = (state["accounts"] as? [String: Any]) ?? [:]
                var record = (accounts[identity] as? [String: Any]) ?? [:]
                if !result.nickname.isEmpty { record["nickname"] = result.nickname }
                if let avatar = result.avatarUrl { record["avatar"] = avatar }
                if !result.mobile.isEmpty { record["mobile"] = self.maskMobile(result.mobile) }
                accounts[identity] = record
                state["accounts"] = accounts
            }
        }
        return identity
    }

    public func signIn(credentials parsed: Credentials, makePrimary: Bool) async throws -> String {
        let quota = try? await client(credentials: parsed).quota(identity: parsed.identity)
        credentials.save(parsed)
        if makePrimary || activeAccount == nil {
            activeAccount = parsed.identity
        }
        try store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            var record = (accounts[parsed.identity] as? [String: Any]) ?? [:]
            record["uid"] = parsed.uid
            record["deviceHint"] = self.hint(parsed.deviceId)
            if let quota {
                record["quota"] = quota.toDictionary()
                record.removeValue(forKey: "quotaError")
            } else {
                record.removeValue(forKey: "quota")
                record["quotaError"] = true
            }
            record["rewardPaused"] = false
            record["archived"] = false
            if record["ledger"] == nil { record["ledger"] = [String: Any]() }
            accounts[parsed.identity] = record
            state["accounts"] = accounts
            if makePrimary || state["primaryAccountId"] == nil || state["primaryAccountId"] is NSNull {
                state["primaryAccountId"] = parsed.identity
            }
            state["activeAccountId"] = self.activeAccount ?? NSNull()
        }
        _ = try? await refreshProfile(identity: parsed.identity)
        return parsed.identity
    }

    public func accounts() -> [AccountSummary] {
        let state = store.state()
        guard let records = state["accounts"] as? [String: Any] else { return [] }
        let primary = (state["primaryAccountId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let active = activeAccount
        var list: [AccountSummary] = []
        for (identity, rawRecord) in records {
            guard credentials.load(identity) != nil,
                  let record = rawRecord as? [String: Any] else { continue }
            let localName = (record["localName"] as? String) ?? ""
            let nick = localName.isEmpty ? ((record["nickname"] as? String) ?? "") : localName
            let quotaDict = record["quota"] as? [String: Any]
            let balance = quotaDict.flatMap { Quota.fromDictionary($0) }
            list.append(AccountSummary(
                identity: identity,
                uid: (record["uid"] as? String) ?? "",
                deviceHint: (record["deviceHint"] as? String) ?? "****",
                balance: balance,
                paused: (record["rewardPaused"] as? Bool) ?? false,
                primary: identity == primary,
                active: identity == active,
                quotaRejected: (record["quotaError"] as? Bool) ?? false,
                nickname: nick,
                avatarUrl: (record["avatar"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                mobile: (record["mobile"] as? String) ?? "",
                followers: (record["followers"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
                following: (record["following"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil },
                subscriptionCount: (record["subscriptionCount"] as? NSNumber).flatMap { $0.intValue >= 0 ? $0.intValue : nil }
            ))
        }
        return list.sorted { a, b in
            if a.primary != b.primary { return a.primary }
            if a.active != b.active { return a.active }
            return a.uid < b.uid
        }
    }

    public func exportCookie(identity: String) throws -> String {
        guard let cred = credentials.load(identity) else {
            throw XmlyError("missing_account", "该账号的登录信息已失效，请重新登录")
        }
        return cred.cookie
    }

    public func switchAccount(identity: String) throws {
        guard credentials.load(identity) != nil else {
            throw XmlyError("missing_account", "请先登录该账号")
        }
        if activeAccount == identity { return }
        activeAccount = identity
        try store.transaction { state in
            state["activeAccountId"] = identity
        }
    }

    public func setPrimaryAccount(identity: String) throws {
        guard credentials.load(identity) != nil else {
            throw XmlyError("missing_account", "请先登录该账号")
        }
        activeAccount = identity
        try store.transaction { state in
            state["primaryAccountId"] = identity
            state["activeAccountId"] = identity
        }
    }

    public func signOut(identity: String?) {
        guard let identity else { return }
        credentials.remove(identity)
        if activeAccount == identity { activeAccount = nil }
        try? store.transaction { state in
            if (state["activeAccountId"] as? String) == identity {
                state["activeAccountId"] = NSNull()
            }
        }
    }

    public func removeAccount(identity: String) {
        signOut(identity: identity)
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            accounts.removeValue(forKey: identity)
            state["accounts"] = accounts
            if accounts.isEmpty {
                state["primaryAccountId"] = NSNull()
                state["activeAccountId"] = NSNull()
                self.activeAccount = nil
                return
            }
            if (state["primaryAccountId"] as? String) == identity {
                let next = accounts.keys.first
                state["primaryAccountId"] = next ?? NSNull()
                if self.activeAccount == nil { self.activeAccount = next }
                state["activeAccountId"] = self.activeAccount ?? NSNull()
            }
        }
    }

    public func refreshProfile(identity: String) async throws -> UserProfile {
        let c = try client(identity)
        let profile = try await XmlyExperience(client: c).profile()
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            if !profile.nickname.isEmpty { record["nickname"] = profile.nickname }
            if let avatar = profile.avatarUrl { record["avatar"] = avatar }
            if !profile.intro.isEmpty { record["intro"] = profile.intro }
            if let f = profile.followers { record["followers"] = f }
            if let fl = profile.following { record["following"] = fl }
            if let s = profile.subscriptions { record["subscriptionCount"] = s }
            accounts[identity] = record
            state["accounts"] = accounts
        }
        return profile
    }

    public func renameAccount(identity: String, nickname: String) {
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            record["localName"] = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            accounts[identity] = record
            state["accounts"] = accounts
        }
    }

    public func refreshQuota(identity: String) async throws -> Quota {
        let quota = try await client(identity).quota(identity: identity)
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            record["quota"] = quota.toDictionary()
            record.removeValue(forKey: "quotaError")
            accounts[identity] = record
            state["accounts"] = accounts
        }
        return quota
    }

    public func claimOnce(identity: String) async throws -> Quota {
        do {
            let c = try client(identity)
            let rewards = XmlyRewards(client: c)
            _ = try await rewards.claim()
            let quota = try await c.quota(identity: identity)
            try? store.transaction { state in
                var accounts = (state["accounts"] as? [String: Any]) ?? [:]
                guard var record = accounts[identity] as? [String: Any] else { return }
                record["quota"] = quota.toDictionary()
                accounts[identity] = record
                state["accounts"] = accounts
            }
            return quota
        } catch {
            let definitive = (error as? XmlyError)?.definitive == true
            if !definitive {
                try? store.transaction { state in
                    var accounts = (state["accounts"] as? [String: Any]) ?? [:]
                    guard var record = accounts[identity] as? [String: Any] else { return }
                    record["rewardPaused"] = true
                    accounts[identity] = record
                    state["accounts"] = accounts
                }
            }
            throw error
        }
    }

    public func resumeRewards(identity: String) {
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            record["rewardPaused"] = false
            accounts[identity] = record
            state["accounts"] = accounts
        }
    }

    public func refreshRewards(identity: String) async throws -> Quota {
        let c = try client(identity)
        let rewards = XmlyRewards(client: c)
        let quota = try await rewards.refresh(enabled: autoClaim()) {
            try await c.quota(identity: identity)
        }
        try? store.transaction { state in
            var accounts = (state["accounts"] as? [String: Any]) ?? [:]
            guard var record = accounts[identity] as? [String: Any] else { return }
            record["quota"] = quota.toDictionary()
            if !rewards.lastError.isEmpty {
                record["rewardPaused"] = true
            }
            accounts[identity] = record
            state["accounts"] = accounts
        }
        return quota
    }

    // MARK: - Bookmarks, Positions & PlaySession

    public func bookmarks() -> [Bookmark] {
        guard let identity = activeAccount,
              let library = store.state()["library"] as? [String: Any],
              let account = library[identity] as? [String: Any],
              let items = account["bookmarks"] as? [[String: Any]] else { return [] }
        return items.compactMap { Bookmark.fromDictionary($0) }.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    public func addBookmark(track: Track, positionMs: Int64) -> [Bookmark] {
        guard let identity = activeAccount else { return [] }
        let pos = max(0, positionMs)
        try? store.transaction { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            var account = (library[identity] as? [String: Any]) ?? [:]
            let existing = (account["bookmarks"] as? [[String: Any]]) ?? []
            var kept = existing.filter { Bookmark.fromDictionary($0)?.track.id != track.id }
            kept.append(Bookmark(track: track, positionMs: pos, createdAt: Int64(Date().timeIntervalSince1970 * 1000)).toDictionary())
            account["bookmarks"] = kept
            library[identity] = account
            state["library"] = library
        }
        return bookmarks()
    }

    @discardableResult
    public func removeBookmark(trackId: String) -> [Bookmark] {
        guard let identity = activeAccount else { return [] }
        try? store.transaction { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            guard var account = library[identity] as? [String: Any],
                  let existing = account["bookmarks"] as? [[String: Any]] else { return }
            account["bookmarks"] = existing.filter { Bookmark.fromDictionary($0)?.track.id != trackId }
            library[identity] = account
            state["library"] = library
        }
        return bookmarks()
    }

    public func positions() -> [PlayPosition] {
        guard let identity = activeAccount,
              let library = store.state()["library"] as? [String: Any],
              let account = library[identity] as? [String: Any],
              let items = account["positions"] as? [[String: Any]] else { return [] }
        return items.compactMap { PlayPosition.fromDictionary($0) }
    }

    @discardableResult
    public func rememberPosition(track: Track, positionSeconds: Double) -> [PlayPosition] {
        guard let identity = activeAccount, !track.albumKey.isEmpty, positionSeconds.isFinite else {
            return positions()
        }
        let pos = max(0, min(positionSeconds, 2_147_483_647))
        let entry = PlayPosition(track: track, positionSeconds: pos, at: Int64(Date().timeIntervalSince1970 * 1000)).toDictionary()
        try? store.transaction { state in
            var library = (state["library"] as? [String: Any]) ?? [:]
            var account = (library[identity] as? [String: Any]) ?? [:]
            let existing = (account["positions"] as? [[String: Any]]) ?? []
            var perAlbum: [String: Int] = [track.albumKey: 1]
            var kept: [[String: Any]] = [entry]
            for row in existing {
                let rowAlbum = (row["album_id"] as? String) ?? ""
                let rowNum = (row["number"] as? String) ?? ""
                if rowAlbum == track.albumKey && rowNum == track.number { continue }
                let count = perAlbum[rowAlbum] ?? 0
                if count >= Self.maxPositionsPerAlbum { continue }
                perAlbum[rowAlbum] = count + 1
                kept.append(row)
                if kept.count >= Self.maxPositionRows { break }
            }
            account["positions"] = kept
            library[identity] = account
            state["library"] = library
        }
        return positions()
    }

    public func playSession() -> PlaySession? {
        PlaySession.fromDictionary(store.state()["queue"] as? [String: Any])
    }

    public func savePlaySession(_ session: PlaySession?) {
        try? store.transaction { state in
            state["queue"] = session?.toDictionary() ?? [String: Any]()
        }
    }

    // MARK: - Settings

    public func autoClaim() -> Bool {
        (settingsDict()["autoClaim"] as? Bool) ?? true
    }

    public func setAutoClaim(_ enabled: Bool) {
        updateSettings { $0["autoClaim"] = enabled }
    }

    public func themeMode() -> String {
        ((appearanceDict()["themeMode"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "system"
    }

    public func setThemeMode(_ mode: String) {
        updateAppearance { $0["themeMode"] = mode }
    }

    public func oledBlack() -> Bool {
        (appearanceDict()["oledBlack"] as? Bool) ?? false
    }

    public func setOledBlack(_ enabled: Bool) {
        updateAppearance { $0["oledBlack"] = enabled }
    }

    public func seedColor() -> UInt32 {
        if let n = appearanceDict()["seedColor"] as? NSNumber {
            let v = UInt32(bitPattern: Int32(truncatingIfNeeded: n.int64Value))
            if v != 0 { return v }
        }
        return 0xFFE57373
    }

    public func setSeedColor(_ argb: UInt32) {
        updateAppearance { $0["seedColor"] = Int(Int32(bitPattern: argb)) }
    }

    public func playbackQuality() -> String {
        ((playbackDict()["quality"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "auto"
    }

    public func setPlaybackQuality(_ quality: String) {
        updatePlayback { $0["quality"] = quality }
    }

    public func effectPreset() -> String {
        ((playbackDict()["effectPreset"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "off"
    }

    public func effectStrength() -> Int {
        max(0, min(100, (playbackDict()["effectStrength"] as? NSNumber)?.intValue ?? 50))
    }

    public func setEffect(preset: String, strength: Int) {
        updatePlayback {
            $0["effectPreset"] = preset
            $0["effectStrength"] = max(0, min(100, strength))
        }
    }

    public func playVolume() -> Float {
        let v = (playbackDict()["volume"] as? NSNumber)?.floatValue ?? 1.0
        return max(0, min(1, v))
    }

    public func setPlayVolume(_ volume: Float) {
        updatePlayback { $0["volume"] = Double(max(0, min(1, volume))) }
    }

    public func playSpeed() -> Float {
        let v = (playbackDict()["speed"] as? NSNumber)?.floatValue ?? 1.0
        return v.isFinite ? max(0.5, min(3.0, v)) : 1.0
    }

    public func setPlaySpeed(_ speed: Float) {
        updatePlayback { $0["speed"] = Double(max(0.5, min(3.0, speed))) }
    }

    public func skipTrimEnabled() -> Bool {
        (playbackDict()["skipTrim"] as? Bool) ?? false
    }

    public func skipTrimMode() -> String {
        ((playbackDict()["skipMode"] as? String).flatMap { $0.isEmpty ? nil : $0 }) ?? "smart"
    }

    public func introSkipSeconds() -> Int {
        max(0, min(Self.maxSkipSeconds, (playbackDict()["introSeconds"] as? NSNumber)?.intValue ?? Self.defaultSkipSeconds))
    }

    public func outroSkipSeconds() -> Int {
        max(0, min(Self.maxSkipSeconds, (playbackDict()["outroSeconds"] as? NSNumber)?.intValue ?? Self.defaultSkipSeconds))
    }

    public func setSkipTrim(enabled: Bool, intro: Int, outro: Int, mode: String) {
        updatePlayback {
            $0["skipTrim"] = enabled
            $0["skipMode"] = (mode == "manual") ? "manual" : "smart"
            $0["introSeconds"] = max(0, min(Self.maxSkipSeconds, intro))
            $0["outroSeconds"] = max(0, min(Self.maxSkipSeconds, outro))
        }
    }

    public func danmakuEnabled() -> Bool {
        (playbackDict()["danmaku"] as? Bool) ?? true
    }

    public func setDanmakuEnabled(_ enabled: Bool) {
        updatePlayback { $0["danmaku"] = enabled }
    }

    public func listeningTabOrder() -> [String] {
        guard let raw = settingsDict()["listeningTabs"] as? String, !raw.isEmpty else { return [] }
        return raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    public func setListeningTabOrder(_ order: [String]) {
        updateSettings { $0["listeningTabs"] = order.joined(separator: ",") }
    }

    public func channelPreferences() -> ([Int], Set<Int>) {
        guard let node = settingsDict()["homeChannels"] as? [String: Any] else { return ([], []) }
        let order = ((node["order"] as? [NSNumber]) ?? []).map { $0.intValue }.filter { $0 != 0 }
        let hidden = Set(((node["hidden"] as? [NSNumber]) ?? []).map { $0.intValue }.filter { $0 != 0 })
        return (order, hidden)
    }

    public func setChannelPreferences(order: [Int], hidden: Set<Int>) {
        updateSettings {
            $0["homeChannels"] = [
                "order": order,
                "hidden": Array(hidden),
            ]
        }
    }

    // MARK: - Backup Bridge

    public func storageState() -> [String: Any] { store.state() }
    public func credentialIdentities() -> [String] { credentials.identities() }
    public func credentialsFor(_ identity: String) -> Credentials? { credentials.load(identity) }
    public func saveCredentials(_ value: Credentials) { credentials.save(value) }

    public func replaceState(_ next: [String: Any]) throws {
        try store.transaction { current in
            current = next
        }
        loadActiveAccount()
    }

    public func loadActiveAccount() {
        let stateId = (store.state()["activeAccountId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if let stateId, credentials.load(stateId) != nil {
            activeAccount = stateId
        } else if let cur = activeAccount, credentials.load(cur) != nil {
            // keep current
        } else {
            activeAccount = nil
        }
    }

    // MARK: - Internal Helpers

    private func settingsDict() -> [String: Any] {
        (store.state()["settings"] as? [String: Any]) ?? [:]
    }

    private func appearanceDict() -> [String: Any] {
        (settingsDict()["appearance"] as? [String: Any]) ?? [:]
    }

    private func playbackDict() -> [String: Any] {
        (settingsDict()["playback"] as? [String: Any]) ?? [:]
    }

    private func updateSettings(_ change: (inout [String: Any]) -> Void) {
        try? store.transaction { state in
            var s = (state["settings"] as? [String: Any]) ?? [:]
            change(&s)
            state["settings"] = s
        }
    }

    private func updateAppearance(_ change: (inout [String: Any]) -> Void) {
        updateSettings { s in
            var a = (s["appearance"] as? [String: Any]) ?? [:]
            change(&a)
            s["appearance"] = a
        }
    }

    private func updatePlayback(_ change: (inout [String: Any]) -> Void) {
        updateSettings { s in
            var p = (s["playback"] as? [String: Any]) ?? [:]
            change(&p)
            s["playback"] = p
        }
    }

    private func hint(_ deviceId: String) -> String {
        deviceId.count <= 4 ? "****" : "…" + deviceId.suffix(4)
    }

    private func maskMobile(_ mobile: String) -> String {
        mobile.count >= 7 ? "\(mobile.prefix(3))****\(mobile.suffix(4))" : mobile
    }
}
