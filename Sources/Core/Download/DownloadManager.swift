import Combine
import Foundation

public enum DownloadState: String, Codable, Equatable {
    case queued = "QUEUED"
    case running = "RUNNING"
    case paused = "PAUSED"
    case done = "DONE"
    case failed = "FAILED"
}

public struct DownloadTaskItem: Identifiable, Equatable {
    public var id: String { track.id }
    public let track: Track
    public var path: String
    public var requestQuality: String?
    public var quality: String
    public var received: Int64
    public var total: Int64
    public var state: DownloadState
    public var error: String?

    public var progress: Double {
        if state == .done { return 1.0 }
        if total > 0 { return max(0, min(1, Double(received) / Double(total))) }
        return 0
    }

    public init(
        track: Track,
        path: String,
        requestQuality: String? = nil,
        quality: String = "",
        received: Int64 = 0,
        total: Int64 = 0,
        state: DownloadState = .queued,
        error: String? = nil
    ) {
        self.track = track
        self.path = path
        self.requestQuality = requestQuality
        self.quality = quality
        self.received = received
        self.total = total
        self.state = state
        self.error = error
    }

    public func toDictionary() -> [String: Any] {
        [
            "path": path,
            "quality": quality,
            "request_quality": requestQuality ?? NSNull(),
            "received": received,
            "total": total,
            "state": state.rawValue,
            "error": error ?? NSNull(),
            "track": [
                "number": track.number,
                "title": track.title,
                "artist": track.artist,
                "album": track.album,
                "album_id": track.albumKey,
                "duration": track.duration,
                "cover_url": track.coverUrl ?? NSNull(),
            ] as [String: Any],
        ]
    }

    public static func fromDictionary(_ value: [String: Any]) -> DownloadTaskItem? {
        guard let path = value["path"] as? String, !path.isEmpty,
              let trackDict = value["track"] as? [String: Any],
              let number = trackDict["number"] as? String, !number.isEmpty,
              let track = try? Track(
                rawId: number,
                title: (trackDict["title"] as? String) ?? "",
                artist: (trackDict["artist"] as? String) ?? "",
                album: (trackDict["album"] as? String) ?? "",
                albumId: (trackDict["album_id"] as? String) ?? "",
                duration: (trackDict["duration"] as? NSNumber)?.doubleValue ?? 0,
                coverUrl: (trackDict["cover_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
              ) else { return nil }

        let rawState = (value["state"] as? String) ?? "QUEUED"
        let parsedState = DownloadState(rawValue: rawState) ?? .queued
        // Any task that was RUNNING when process exited is reset to PAUSED
        let restoredState: DownloadState = (parsedState == .running) ? .paused : parsedState
        return DownloadTaskItem(
            track: track,
            path: path,
            requestQuality: (value["request_quality"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            quality: (value["quality"] as? String) ?? "",
            received: (value["received"] as? NSNumber)?.int64Value ?? 0,
            total: (value["total"] as? NSNumber)?.int64Value ?? 0,
            state: restoredState,
            error: (value["error"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

public final class DownloadManager: ObservableObject {
    private static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "flac"]

    @Published public private(set) var tasks: [DownloadTaskItem] = []

    private let store: AppStorage
    private let audioDirectory: URL
    private let resolveTrack: (Track, String) async throws -> ResolvedAudio
    private let qualityProvider: () -> String
    private let downloadSession: URLSession
    private var pumpTask: Task<Void, Never>?
    private var currentTask: Task<Bool, Never>?

    private let stateLock = NSLock()
    private var internalTasks: [DownloadTaskItem] = []

    public init(
        store: AppStorage,
        audioDirectory: URL,
        resolveTrack: @escaping (Track, String) async throws -> ResolvedAudio,
        qualityProvider: @escaping () -> String
    ) {
        self.store = store
        self.audioDirectory = audioDirectory
        self.resolveTrack = resolveTrack
        self.qualityProvider = qualityProvider
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.downloadSession = URLSession(configuration: config)
        let initial = Self.load(from: store)
        self.internalTasks = initial
        self.tasks = initial
        pruneMissing()
    }

    deinit {
        downloadSession.invalidateAndCancel()
    }

    public func enqueue(_ tracks: [Track], quality: String? = nil) {
        guard !tracks.isEmpty else { return }
        let addedCount: Int = mutateTasks { list in
            let known = Set(list.map { $0.id })
            var added: [DownloadTaskItem] = []
            for track in tracks where !known.contains(track.id) {
                added.append(DownloadTaskItem(
                    track: track,
                    path: fileURL(for: track).path,
                    requestQuality: quality
                ))
            }
            list.append(contentsOf: added)
            return added.count
        }
        guard addedCount > 0 else { return }
        persist()
        startPump()
    }

    public func pause(id: String) {
        let state = stateOf(id: id)
        guard let state, state != .done else { return }
        if state == .running {
            cancelCurrentTask()
        }
        update(id: id) { $0.state = .paused }
        persist()
    }

    public func resume(id: String) {
        let state = stateOf(id: id)
        guard let state, state != .done && state != .running else { return }
        update(id: id) {
            $0.state = .queued
            $0.error = nil
        }
        persist()
        startPump()
    }

    public func retry(id: String) {
        resume(id: id)
    }

    public func remove(id: String) {
        var removedPath: String?
        let wasRunning = mutateTasks { list -> Bool in
            guard let idx = list.firstIndex(where: { $0.id == id }) else { return false }
            let item = list.remove(at: idx)
            removedPath = item.path
            return item.state == .running
        }
        if wasRunning { cancelCurrentTask() }
        if let removedPath {
            try? FileManager.default.removeItem(atPath: removedPath)
        }
        persist()
    }

    public func clearFinished() {
        let paths = mutateTasks { list -> [String] in
            let finished = list.filter { $0.state == .done }.map { $0.path }
            list.removeAll { $0.state == .done }
            return finished
        }
        for path in paths { try? FileManager.default.removeItem(atPath: path) }
        persist()
    }

    public func clearAll() {
        cancelCurrentTask()
        let paths = mutateTasks { list -> [String] in
            let all = list.map { $0.path }
            list.removeAll()
            return all
        }
        for path in paths { try? FileManager.default.removeItem(atPath: path) }
        persist()
    }

    public func localFile(trackId: String) -> URL? {
        stateLock.lock()
        let task = internalTasks.first(where: { $0.id == trackId })
        stateLock.unlock()
        guard let task, task.state == .done else { return nil }
        let url = URL(fileURLWithPath: task.path)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.int64Value > 0,
           task.total <= 0 || size.int64Value == task.total {
            return url
        }
        return nil
    }

    public func hasLocal(trackId: String) -> Bool {
        localFile(trackId: trackId) != nil
    }

    public func totalBytes() -> Int64 {
        stateLock.lock()
        let snapshot = internalTasks
        stateLock.unlock()
        return snapshot.filter { $0.state == .done }.reduce(Int64(0)) { sum, item in
            let size = (try? FileManager.default.attributesOfItem(atPath: item.path)[.size] as? NSNumber)?.int64Value ?? 0
            return sum + size
        }
    }

    public func pruneMissing() {
        let pruned = mutateTasks { list -> Bool in
            let before = list.count
            list.removeAll { $0.state == .done && !FileManager.default.fileExists(atPath: $0.path) }
            return list.count != before
        }
        if pruned { persist() }
    }

    private func setCurrentTask(_ task: Task<Bool, Never>?) {
        stateLock.lock()
        currentTask = task
        stateLock.unlock()
    }

    private func cancelCurrentTask() {
        stateLock.lock()
        let active = currentTask
        stateLock.unlock()
        active?.cancel()
    }

    private func clearPumpTask() {
        stateLock.lock()
        pumpTask = nil
        stateLock.unlock()
    }

    private func startPump() {
        stateLock.lock()
        if let pumpTask, !pumpTask.isCancelled {
            stateLock.unlock()
            return
        }
        let created = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            defer {
                self.clearPumpTask()
                self.persist()
            }
            var completedOne = false
            while true {
                guard let next = self.nextQueued() else { break }
                if completedOne {
                    let pauseMs = UInt64.random(in: 1200...2000)
                    try? await Task.sleep(nanoseconds: pauseMs * 1_000_000)
                    if Task.isCancelled { break }
                }
                let job = Task { await self.download(task: next) }
                self.setCurrentTask(job)
                let shouldStopQueue = await job.value
                self.setCurrentTask(nil)
                completedOne = true
                if shouldStopQueue { break }
            }
        }
        pumpTask = created
        stateLock.unlock()
    }

    private func nextQueued() -> DownloadTaskItem? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return internalTasks.first { $0.state == .queued }
    }

    /// 返回 `true` 表示触发风控/听时不足/登录失效，应立即停止后续队列，避免连续撞接口。
    private func download(task: DownloadTaskItem) async -> Bool {
        update(id: task.id) {
            $0.state = .running
            $0.error = nil
        }
        persist()
        var attempt = 0
        while true {
            guard stateOf(id: task.id) == .running else { return false }
            do {
                let path = try await fetch(task: task)
                if stateOf(id: task.id) != .running { return false }
                let length = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
                guard length > 0 else { throw XmlyError("empty_audio", "下载文件为空") }
                update(id: task.id) {
                    guard $0.state == .running else { return }
                    $0.path = path
                    $0.state = .done
                    $0.received = length
                    $0.total = length
                    $0.error = nil
                }
                persist()
                return false
            } catch is CancellationError {
                return false
            } catch {
                guard !Task.isCancelled, stateOf(id: task.id) == .running else { return false }
                let errCode = (error as? XmlyError)?.code ?? ""
                let msg = error.localizedDescription
                let isAbortingError = errCode == "rate_limited" ||
                    errCode == "login_expired" ||
                    errCode == "insufficient_quota" ||
                    msg.contains("HTTP 429")
                if !isAbortingError && msg.contains("HTTP 403") && attempt < 1 {
                    attempt += 1
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    continue
                }
                update(id: task.id) {
                    guard $0.state == .running else { return }
                    $0.state = .failed
                    $0.error = msg.isEmpty ? "下载失败" : msg
                }
                persist()
                return isAbortingError
            }
        }
    }

    private func fetch(task: DownloadTaskItem) async throws -> String {
        let resolved = try await resolveTrack(task.track, task.requestQuality ?? qualityProvider())
        let file = fileURL(for: task.track, resolvedUrl: resolved.url)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if file.path != task.path {
            update(id: task.id) { $0.path = file.path }
        }
        let existingSize = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard let url = URL(string: resolved.url) else {
            throw XmlyError("invalid_media", "音频地址无效")
        }
        var request = URLRequest(url: url)
        let hasUA = resolved.headers.keys.contains { $0.caseInsensitiveCompare("User-Agent") == .orderedSame }
        if !hasUA {
            request.setValue(XmlyUserAgent.mediaStream, forHTTPHeaderField: "User-Agent")
        }
        for (k, v) in resolved.headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        if existingSize > 0 {
            request.setValue("bytes=\(existingSize)-", forHTTPHeaderField: "Range")
        }

        var (asyncBytes, response) = try await downloadSession.bytes(for: request)
        try Task.checkCancellation()
        if existingSize > 0, let http = response as? HTTPURLResponse, http.statusCode == 416 {
            if http.value(forHTTPHeaderField: "Content-Range")?.lowercased() == "bytes */\(existingSize)" {
                return file.path
            }
            request.setValue(nil, forHTTPHeaderField: "Range")
            (asyncBytes, response) = try await downloadSession.bytes(for: request)
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw XmlyError("invalid_range", "无法验证断点，完整下载失败")
            }
        }
        guard let http = response as? HTTPURLResponse else {
            throw XmlyError("network", "网络响应无效")
        }
        guard http.statusCode == 200 || http.statusCode == 206 else {
            throw XmlyError("http_error", "HTTP \(http.statusCode)")
        }
        let isPartial = http.statusCode == 206
        let startOffset: Int64 = isPartial ? existingSize : 0
        var totalBytes = max(0, http.expectedContentLength)
        if isPartial {
            guard let range = http.value(forHTTPHeaderField: "Content-Range")?.lowercased(),
                  let length = range.split(separator: "/").last.flatMap({ Int64($0) }), length > startOffset,
                  range == "bytes \(startOffset)-\(length - 1)/\(length)",
                  http.expectedContentLength < 0 || http.expectedContentLength == length - startOffset else {
                throw XmlyError("invalid_range", "断点与音频长度不一致，请重新下载")
            }
            totalBytes = length
        }
        update(id: task.id) {
            $0.received = startOffset
            $0.total = totalBytes
            $0.quality = resolved.actualQuality
        }

        if !FileManager.default.fileExists(atPath: file.path) || !isPartial {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        if isPartial && startOffset > 0 {
            try handle.seekToEnd()
        } else {
            try handle.truncate(atOffset: 0)
        }

        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var written = startOffset
        var lastPublish = Date()

        for try await byte in asyncBytes {
            try Task.checkCancellation()
            if buffer.isEmpty && stateOf(id: task.id) != .running { throw CancellationError() }
            buffer.append(byte)
            if buffer.count >= 64 * 1024 {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                let now = Date()
                if now.timeIntervalSince(lastPublish) > 0.35 {
                    lastPublish = now
                    let snapshot = written
                    update(id: task.id) { $0.received = snapshot }
                }
            }
        }
        try Task.checkCancellation()
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
            let snapshot = written
            update(id: task.id) { $0.received = snapshot }
        }
        guard written > 0, totalBytes == 0 || written == totalBytes else {
            throw XmlyError("incomplete_audio", "下载文件不完整")
        }
        try handle.synchronize()
        return file.path
    }

    private func fileURL(for track: Track, resolvedUrl: String? = nil) -> URL {
        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        var ext = "m4a"
        if let resolvedUrl {
            let clean = resolvedUrl.split(separator: "?").first.map(String.init) ?? resolvedUrl
            let candidate = (clean as NSString).pathExtension.lowercased()
            if Self.audioExtensions.contains(candidate) {
                ext = candidate
            }
        } else if let rawExt = track.audioExt, Self.audioExtensions.contains(rawExt.lowercased()) {
            ext = rawExt.lowercased()
        }
        return audioDirectory.appendingPathComponent("\(track.number).\(ext)")
    }

    private func stateOf(id: String) -> DownloadState? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return internalTasks.first(where: { $0.id == id })?.state
    }

    private func mutateTasks<T>(_ change: (inout [DownloadTaskItem]) -> T) -> T {
        stateLock.lock()
        let result = change(&internalTasks)
        let snapshot = internalTasks
        stateLock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.tasks = snapshot
        }
        return result
    }

    private func update(id: String, _ change: @escaping (inout DownloadTaskItem) -> Void) {
        mutateTasks { list in
            if let idx = list.firstIndex(where: { $0.id == id }) {
                var item = list[idx]
                change(&item)
                list[idx] = item
            }
        }
    }

    private static func load(from store: AppStorage) -> [DownloadTaskItem] {
        guard let arr = store.state()["downloads"] as? [[String: Any]] else { return [] }
        return arr.compactMap { DownloadTaskItem.fromDictionary($0) }
    }

    private func persist() {
        stateLock.lock()
        let snapshot = internalTasks.map { $0.toDictionary() }
        stateLock.unlock()
        try? store.transaction { state in
            state["downloads"] = snapshot
        }
    }
}
