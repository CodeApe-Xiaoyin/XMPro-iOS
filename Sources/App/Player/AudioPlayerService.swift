import AVFoundation
import Combine
import Foundation
import MediaPlayer
import UIKit

public final class AudioPlayerService: NSObject, ObservableObject {
    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var positionMs: Int64 = 0
    @Published public private(set) var durationMs: Int64 = 0
    @Published public private(set) var currentMediaId: String?
    @Published public private(set) var lastError: (message: String, positionMs: Int64)?
    public private(set) var actualAssetDurationMs: Int64 = 0

    public var onTrackEnded: ((String?) -> Void)?
    public var onActualDurationObserved: ((String, Int64) -> Void)?
    public var onRemoteNext: (() -> Void)?
    public var onRemotePrevious: (() -> Void)?
    public var onRemoteToggle: (() -> Void)?
    public var onUserPause: (() -> Void)?

    private final class PreloadedSlot {
        let mediaId: String
        let url: URL
        let item: AVPlayerItem
        let requestedStartMs: Int64
        var preSeekedMs: Int64 = 0
        var actualDurationMs: Int64 = 0
        var observer: NSKeyValueObservation?

        init(mediaId: String, url: URL, item: AVPlayerItem, requestedStartMs: Int64) {
            self.mediaId = mediaId
            self.url = url
            self.item = item
            self.requestedStartMs = requestedStartMs
        }
    }

    private let player = AVQueuePlayer()
    private var preloadedSlot: PreloadedSlot?
    private var timeObserver: Any?
    private var statusObserver: NSKeyValueObservation?
    private var rateObserver: NSKeyValueObservation?
    private var currentTitle: String = ""
    private var currentArtist: String = ""
    private var currentAlbum: String = ""
    private var currentArtworkUrl: String?
    private var cachedArtwork: (url: String, image: MPMediaItemArtwork)?
    private var desiredSpeed: Float = 1.0
    private var desiredVolume: Float = 1.0
    private var pendingSeekMs: Int64 = 0
    private var seeking = false
    private var seekSeq = 0
    public private(set) var wantsPlayback = false
    private var interrupted = false
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var lastNowPlayingSyncTime: CFTimeInterval = 0
    private var isInBackground: Bool = false
    private let audioSessionQueue = DispatchQueue(label: "com.teikengstudio.xmpro.audiosession", qos: .userInitiated)
    private var audioSessionConfigured: Bool = false
    private var forcePlaybackNoInterrupt: Bool = false

    /// 开启/关闭「强制播放（防其他 App 音频打断）」：
    /// 开启后采用 `.playback` + `.mixWithOthers` 混音通道并在系统中断事件中主动保活，切换游戏/微信/短视频时不被打断暂停。
    public func setForcePlayback(_ enabled: Bool) {
        guard forcePlaybackNoInterrupt != enabled || !audioSessionConfigured else { return }
        forcePlaybackNoInterrupt = enabled
        audioSessionQueue.async { [weak self] in
            guard let self else { return }
            let activated = self.applyAudioSessionCategoryLocked(forceMix: enabled)
            guard activated else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.wantsPlayback, !self.interrupted,
                      self.player.currentItem != nil, self.player.timeControlStatus != .playing else { return }
                self.player.volume = self.desiredVolume
                self.player.playImmediately(atRate: self.desiredSpeed)
                self.isPlaying = true
                self.updateNowPlayingInfo()
            }
        }
    }

    @discardableResult
    private func applyAudioSessionCategoryLocked(forceMix: Bool) -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            if forceMix {
                try session.setCategory(
                    .playback,
                    mode: .default,
                    options: [.mixWithOthers, .allowAirPlay, .allowBluetoothA2DP]
                )
            } else {
                try session.setCategory(
                    .playback,
                    mode: .spokenAudio,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
            }
            self.audioSessionConfigured = true
            try session.setActive(true)
            return true
        } catch {
            // Best-effort activation (e.g., real cellular phone call owns the audio route)
            return false
        }
    }

    public func setBackgroundMode(_ inBackground: Bool) {
        isInBackground = inBackground
        if let item = player.currentItem {
            // Keep tight forward buffer in background (~12s ≈ ~200KB for 128kbps)
            // so AVPlayer never buffers a 40MB audiobook chapter into RAM.
            item.preferredForwardBufferDuration = inBackground ? 12.0 : 20.0
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        }
        if let preloaded = preloadedSlot?.item {
            preloaded.preferredForwardBufferDuration = inBackground ? 4.0 : 6.0
            preloaded.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        }
        if inBackground {
            // Artwork is already pushed to MPNowPlayingInfoCenter; drop our local reference if idle
            if !isPlaying { cachedArtwork = nil }
        }
    }

    public override init() {
        super.init()
        player.actionAtItemEnd = .pause
        configureAudioSession()
        configureRemoteCommands()
        observePlayer()
        observeNotifications()
    }

    deinit {
        if let observer = timeObserver {
            player.removeTimeObserver(observer)
        }
        statusObserver?.invalidate()
        rateObserver?.invalidate()
        preloadedSlot?.observer?.invalidate()
        preloadedSlot = nil
        NotificationCenter.default.removeObserver(self)
        endBackgroundTransition()
    }

    private func configureAudioSession() {
        let forceMix = forcePlaybackNoInterrupt
        audioSessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.audioSessionConfigured {
                self.applyAudioSessionCategoryLocked(forceMix: forceMix)
            } else {
                try? AVAudioSession.sharedInstance().setActive(true)
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            DispatchQueue.main.async {
                if self.player.currentItem != nil {
                    self.resume()
                } else {
                    self.onRemoteToggle?()
                }
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            DispatchQueue.main.async { self.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.onRemoteToggle?()
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                self?.beginBackgroundTransition()
                self?.onRemoteNext?()
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async {
                self?.beginBackgroundTransition()
                self?.onRemotePrevious?()
            }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [30]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 30
            DispatchQueue.main.async { self?.skipBy(deltaMs: Int64(interval * 1000)) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15
            DispatchQueue.main.async { self?.skipBy(deltaMs: -Int64(interval * 1000)) }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let positionMs = Int64(posEvent.positionTime * 1000)
            DispatchQueue.main.async { self.seekTo(positionMs: positionMs) }
            return .success
        }
    }

    private func observePlayer() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self else { return }
            guard self.player.currentItem != nil, self.pendingSeekMs == 0, !self.seeking,
                  self.wantsPlayback, !self.interrupted else { return }
            if time.isNumeric && time.seconds.isFinite {
                let nextMs = max(0, Int64(time.seconds * 1000))
                if abs(nextMs - self.positionMs) >= 250 {
                    self.positionMs = nextMs
                }
            }
            if let item = self.player.currentItem {
                let dur = item.duration
                if dur.isNumeric && dur.seconds.isFinite && dur.seconds > 0 {
                    let nextDur = Int64(dur.seconds * 1000)
                    if nextDur != self.durationMs {
                        self.durationMs = nextDur
                    }
                }
            }
            let now = CACurrentMediaTime()
            if now - self.lastNowPlayingSyncTime >= 4.0 {
                self.lastNowPlayingSyncTime = now
                self.updateNowPlayingPlaybackProgress()
            }
        }

        rateObserver = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let playing = (player.timeControlStatus == .playing)
                if self.isPlaying != playing {
                    self.isPlaying = playing
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func observeNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleItemDidPlayToEnd(_:)),
            name: .AVPlayerItemDidPlayToEndTime,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleItemFailed(_:)),
            name: .AVPlayerItemFailedToPlayToEndTime,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning(_:)),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
    }

    public func hasMedia() -> Bool {
        player.currentItem != nil
    }

    public func isPreloaded(mediaId: String, url: URL) -> Bool {
        guard let slot = preloadedSlot,
              slot.mediaId == mediaId,
              slot.url == url,
              slot.item.status != .failed else { return false }
        return player.items().contains { $0 === slot.item }
    }

    public func isPreloaded(mediaId: String) -> Bool {
        guard let slot = preloadedSlot,
              slot.mediaId == mediaId,
              slot.item.status != .failed else { return false }
        return player.items().contains { $0 === slot.item }
    }

    private func makePlayerItem(url: URL, headers: [String: String], bufferDuration: TimeInterval) -> AVPlayerItem {
        var assetOptions: [String: Any] = [AVURLAssetPreferPreciseDurationAndTimingKey: false]
        if !url.isFileURL {
            var httpHeaders = headers
            let hasUA = httpHeaders.keys.contains { $0.caseInsensitiveCompare("User-Agent") == .orderedSame }
            if !hasUA {
                httpHeaders["User-Agent"] = XmlyUserAgent.mediaStream
            }
            assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = httpHeaders
        }
        let asset = AVURLAsset(url: url, options: assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        item.preferredForwardBufferDuration = bufferDuration
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        return item
    }

    /// 预加载单条下一集 AVPlayerItem 到 AVQueuePlayer 队列尾部（严格限制单槽位 + 4~6s 轻量化缓冲），
    /// 实现切集时直接 `advanceToNextItem()` 毫秒级无感切播。
    public func preload(
        url: URL,
        headers: [String: String] = [:],
        mediaId: String,
        startPositionMs: Int64 = 0
    ) {
        guard let current = player.currentItem, currentMediaId != mediaId else { return }
        let clampedStart = max(0, startPositionMs)
        if let existing = preloadedSlot,
           existing.mediaId == mediaId,
           existing.url == url,
           existing.requestedStartMs == clampedStart,
           existing.item.status != .failed,
           player.items().contains(where: { $0 === existing.item }) {
            return
        }
        clearPreloaded()

        let bufferSec: TimeInterval = isInBackground ? 4.0 : 6.0
        let item = makePlayerItem(url: url, headers: headers, bufferDuration: bufferSec)
        guard player.canInsert(item, after: current) else { return }

        let slot = PreloadedSlot(mediaId: mediaId, url: url, item: item, requestedStartMs: clampedStart)
        slot.observer = item.observe(\.status, options: [.new]) { [weak self, weak slot] observedItem, _ in
            DispatchQueue.main.async {
                guard let self, let slot, self.preloadedSlot === slot else { return }
                switch observedItem.status {
                case .readyToPlay:
                    let dur = observedItem.duration
                    var actualMs: Int64 = 0
                    if dur.isNumeric && dur.seconds.isFinite && dur.seconds > 0 {
                        actualMs = Int64(dur.seconds * 1000)
                        slot.actualDurationMs = actualMs
                    }
                    // 若开启跳过片头，趁预挂起阶段提前把下一集定位到片头结束位置，切集时零 seek 延迟
                    if slot.requestedStartMs > 0 && (actualMs == 0 || slot.requestedStartMs < actualMs - 1_500) {
                        let targetMs = slot.requestedStartMs
                        let cm = CMTime(seconds: Double(targetMs) / 1000.0, preferredTimescale: 600)
                        observedItem.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak slot] finished in
                            DispatchQueue.main.async {
                                if finished {
                                    slot?.preSeekedMs = targetMs
                                }
                            }
                        }
                    }
                case .failed:
                    // 后台预加载失败静默释放，绝不影响当前正在播放的剧集
                    self.clearPreloaded()
                default:
                    break
                }
            }
        }
        preloadedSlot = slot
        player.insert(item, after: current)
    }

    public func clearPreloaded() {
        if let slot = preloadedSlot {
            preloadedSlot = nil
            slot.observer?.invalidate()
            slot.observer = nil
            if player.currentItem !== slot.item {
                player.remove(slot.item)
            }
            slot.item.cancelPendingSeeks()
            slot.item.asset.cancelLoading()
        }
        let queued = player.items()
        if queued.count > 1 {
            for extra in queued.dropFirst() {
                player.remove(extra)
                extra.cancelPendingSeeks()
                extra.asset.cancelLoading()
            }
        }
    }

    private func attachStatusObserver(to item: AVPlayerItem) {
        statusObserver?.invalidate()
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                guard let self, self.player.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.handleCurrentItemReady(observedItem)
                case .failed:
                    let msg = observedItem.error?.localizedDescription ?? "音频加载失败"
                    self.lastError = (message: "播放失败：\(msg)", positionMs: self.positionMs)
                    self.isPlaying = false
                    self.endBackgroundTransition()
                default:
                    break
                }
            }
        }
    }

    private func handleCurrentItemReady(_ observedItem: AVPlayerItem, preSeekedMs: Int64 = 0) {
        let dur = observedItem.duration
        if dur.isNumeric && dur.seconds.isFinite && dur.seconds > 0 {
            let actualMs = Int64(dur.seconds * 1000)
            self.actualAssetDurationMs = actualMs
            self.durationMs = actualMs
            if self.pendingSeekMs > 0 && actualMs <= 25_000 && self.pendingSeekMs >= actualMs - 1_000 {
                self.pendingSeekMs = 0
            }
            if let mid = self.currentMediaId {
                self.onActualDurationObserved?(mid, actualMs)
            }
        }
        // 若在 `onActualDurationObserved` 回调中已触发原地切源，则跳过当前旧项起播
        guard self.player.currentItem === observedItem else { return }
        if abs(self.pendingSeekMs - preSeekedMs) > 500 {
            self.seekTo(positionMs: self.pendingSeekMs)
        } else {
            self.pendingSeekMs = 0
            if self.wantsPlayback && !self.interrupted {
                self.player.playImmediately(atRate: self.desiredSpeed)
            }
        }
        self.player.volume = self.desiredVolume
        self.endBackgroundTransition()
        self.updateNowPlayingInfo()
    }

    public func beginBackgroundTransition() {
        endBackgroundTransition()
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "xmpro.transition") { [weak self] in
            self?.endBackgroundTransition()
        }
    }

    public func endBackgroundTransition() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }

    public func start(
        url: URL,
        headers: [String: String] = [:],
        title: String,
        artist: String,
        album: String,
        artworkUrl: String?,
        mediaId: String,
        durationMs: Int64,
        startPositionMs: Int64
    ) {
        configureAudioSession()
        lastError = nil
        wantsPlayback = true
        currentMediaId = mediaId
        currentTitle = title
        currentArtist = artist
        currentAlbum = album
        currentArtworkUrl = artworkUrl
        pendingSeekMs = max(0, startPositionMs)
        seeking = false
        seekSeq += 1
        self.durationMs = max(0, durationMs)
        self.positionMs = max(0, startPositionMs)

        // 优先检测是否命中已预加载的下一集：直接 advanceToNextItem() 实现毫秒级秒切
        let canPromotePreloaded: Bool = {
            guard let slot = preloadedSlot,
                  slot.mediaId == mediaId,
                  slot.url == url,
                  slot.item.status != .failed,
                  player.currentItem != nil else { return false }
            let items = player.items()
            return items.count >= 2 && items[1] === slot.item
        }()

        if canPromotePreloaded, let slot = preloadedSlot {
            preloadedSlot = nil
            slot.observer?.invalidate()
            slot.observer = nil

            let previous = player.currentItem
            actualAssetDurationMs = 0
            slot.item.preferredForwardBufferDuration = isInBackground ? 12.0 : 20.0
            slot.item.canUseNetworkResourcesForLiveStreamingWhilePaused = false

            statusObserver?.invalidate()
            player.automaticallyWaitsToMinimizeStalling = true
            player.advanceToNextItem()

            if let previous, previous !== slot.item {
                previous.cancelPendingSeeks()
                previous.asset.cancelLoading()
            }

            if player.currentItem === slot.item {
                attachStatusObserver(to: slot.item)
                player.volume = desiredVolume
                if slot.item.status == .readyToPlay {
                    handleCurrentItemReady(slot.item, preSeekedMs: slot.preSeekedMs)
                    guard player.currentItem === slot.item else { return }
                } else if pendingSeekMs == 0 && !interrupted {
                    player.playImmediately(atRate: desiredSpeed)
                }
                isPlaying = !interrupted
                updateNowPlayingInfo()
                loadArtworkIfNeeded(artworkUrl)
                return
            }
        }

        // 未命中预加载：清理旧预加载槽位与旧解码器缓存，执行常规冷启动加载
        clearPreloaded()
        if let previous = player.currentItem {
            previous.cancelPendingSeeks()
            previous.asset.cancelLoading()
        }
        actualAssetDurationMs = 0

        let item = makePlayerItem(url: url, headers: headers, bufferDuration: isInBackground ? 12.0 : 20.0)
        attachStatusObserver(to: item)

        player.automaticallyWaitsToMinimizeStalling = true
        player.replaceCurrentItem(with: item)
        player.volume = desiredVolume
        if pendingSeekMs == 0 && !interrupted { player.playImmediately(atRate: desiredSpeed) }
        isPlaying = !interrupted
        updateNowPlayingInfo()
        loadArtworkIfNeeded(artworkUrl)
    }

    public func toggle() {
        if wantsPlayback {
            pause()
        } else {
            resume()
        }
    }

    public func resume() {
        guard player.currentItem != nil else { return }
        wantsPlayback = true
        guard !interrupted else { return }
        configureAudioSession()
        if let item = player.currentItem {
            let dur = item.duration.seconds
            let cur = player.currentTime().seconds
            if dur.isFinite && dur > 0 && cur.isFinite && (dur - cur) < 0.5 {
                player.seek(to: .zero)
            }
        }
        player.volume = desiredVolume
        player.playImmediately(atRate: desiredSpeed)
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func pause() {
        wantsPlayback = false
        player.pause()
        if !seeking, pendingSeekMs == 0, player.currentItem?.status == .readyToPlay {
            let seconds = player.currentTime().seconds
            if seconds.isFinite && seconds >= 0 { positionMs = Int64(seconds * 1000) }
        }
        endBackgroundTransition()
        isPlaying = false
        updateNowPlayingInfo()
        onUserPause?()
    }

    /// 跳过片尾即将无缝切入下一集时的轻量暂停：保留预加载槽位且不触发用户主动暂停回调。
    public func pauseForTransition() {
        wantsPlayback = false
        player.pause()
        isPlaying = false
    }

    public func stop() {
        wantsPlayback = false
        pendingSeekMs = 0
        seeking = false
        seekSeq += 1
        actualAssetDurationMs = 0
        lastError = nil
        statusObserver?.invalidate()
        statusObserver = nil
        clearPreloaded()
        if let previous = player.currentItem {
            previous.cancelPendingSeeks()
            previous.asset.cancelLoading()
        }
        player.pause()
        player.removeAllItems()
        cachedArtwork = nil
        isPlaying = false
        positionMs = 0
        durationMs = 0
        currentMediaId = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        endBackgroundTransition()
    }

    public func seekTo(positionMs: Int64) {
        let clamped = max(0, durationMs > 0 ? min(positionMs, durationMs) : positionMs)
        self.positionMs = clamped
        guard let item = player.currentItem, item.status == .readyToPlay else {
            pendingSeekMs = clamped
            return
        }
        pendingSeekMs = 0
        seeking = true
        seekSeq += 1
        let mySeq = seekSeq
        let cm = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.seekSeq == mySeq, self.player.currentItem === item else { return }
                self.seeking = false
                if self.wantsPlayback && !self.interrupted && self.player.rate == 0 {
                    self.player.playImmediately(atRate: self.desiredSpeed)
                }
                self.updateNowPlayingPlaybackProgress()
            }
        }
    }

    public func skipBy(deltaMs: Int64) {
        seekTo(positionMs: positionMs + deltaMs)
    }

    public func setSpeed(_ speed: Float) {
        desiredSpeed = max(0.5, min(3.0, speed))
        if isPlaying && wantsPlayback && !interrupted {
            player.rate = desiredSpeed
        }
        updateNowPlayingInfo()
    }

    public func setVolume(_ volume: Float) {
        desiredVolume = max(0, min(1, volume))
        player.volume = desiredVolume
    }

    // MARK: - Notifications

    @objc private func handleItemDidPlayToEnd(_ notification: Notification) {
        guard let endedItem = notification.object as? AVPlayerItem,
              endedItem === player.currentItem else { return }
        DispatchQueue.main.async {
            guard endedItem === self.player.currentItem, self.wantsPlayback else { return }
            self.wantsPlayback = false
            self.isPlaying = false
            self.beginBackgroundTransition()
            self.onTrackEnded?(self.currentMediaId)
        }
    }

    @objc private func handleItemFailed(_ notification: Notification) {
        guard let failedItem = notification.object as? AVPlayerItem,
              failedItem === player.currentItem else { return }
        let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        DispatchQueue.main.async {
            guard failedItem === self.player.currentItem else { return }
            self.isPlaying = false
            self.lastError = (message: "播放中断：\(err?.localizedDescription ?? "网络异常")", positionMs: self.positionMs)
            self.endBackgroundTransition()
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch type {
            case .began:
                if self.forcePlaybackNoInterrupt {
                    // 强制防打断模式：先在音频会话队列重新激活混音会话，激活成功才恢复播放（避免真实来电等硬中断误显播放中）
                    self.interrupted = false
                    if self.wantsPlayback {
                        self.audioSessionQueue.async { [weak self] in
                            guard let self else { return }
                            let activated = self.applyAudioSessionCategoryLocked(forceMix: true)
                            DispatchQueue.main.async { [weak self] in
                                guard let self, self.forcePlaybackNoInterrupt, self.wantsPlayback else { return }
                                guard activated else {
                                    self.interrupted = true
                                    self.isPlaying = false
                                    self.updateNowPlayingInfo()
                                    return
                                }
                                self.player.volume = self.desiredVolume
                                self.player.playImmediately(atRate: self.desiredSpeed)
                                self.isPlaying = true
                                self.updateNowPlayingInfo()
                            }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                            guard let self, self.forcePlaybackNoInterrupt, self.wantsPlayback, !self.interrupted,
                                  self.player.currentItem != nil, self.player.timeControlStatus != .playing else { return }
                            self.player.volume = self.desiredVolume
                            self.player.playImmediately(atRate: self.desiredSpeed)
                            self.isPlaying = true
                            self.updateNowPlayingInfo()
                        }
                    }
                    return
                }
                self.interrupted = true
                self.player.pause()
                self.isPlaying = false
                self.updateNowPlayingInfo()
            case .ended:
                self.interrupted = false
                if self.forcePlaybackNoInterrupt {
                    if self.wantsPlayback { self.resume() }
                    return
                }
                if self.wantsPlayback, let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                   AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
                    self.resume()
                } else {
                    self.pause()
                }
            @unknown default:
                break
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else { return }
        if reason == .oldDeviceUnavailable {
            DispatchQueue.main.async {
                self.pause()
            }
        }
    }

    @objc private func handleMemoryWarning(_ notification: Notification) {
        DispatchQueue.main.async {
            self.clearPreloaded()
            if !self.isPlaying {
                self.cachedArtwork = nil
            }
        }
    }

    // MARK: - Now Playing

    private func updateNowPlayingInfo() {
        guard currentMediaId != nil else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentArtist.isEmpty ? currentAlbum : currentArtist,
            MPMediaItemPropertyAlbumTitle: currentAlbum,
            MPMediaItemPropertyPlaybackDuration: Double(durationMs) / 1000.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(positionMs) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(desiredSpeed) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(desiredSpeed),
        ]
        if let cached = cachedArtwork, cached.url == currentArtworkUrl {
            info[MPMediaItemPropertyArtwork] = cached.image
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingPlaybackProgress() {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else { return }
        info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000.0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(positionMs) / 1000.0
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(desiredSpeed) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtworkIfNeeded(_ urlString: String?) {
        guard let urlString, !urlString.isEmpty else { return }
        if cachedArtwork?.url == urlString { return }
        Task.detached(priority: .utility) { [weak self] in
            // 256px is crisp on Lock Screen / Dynamic Island while using ~75% less RAM than 512px
            guard let image = await ImageCache.shared.loadImage(urlString: urlString, maxPixel: 256) else { return }
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            let target = self
            await MainActor.run {
                guard let target, target.currentArtworkUrl == urlString else { return }
                target.cachedArtwork = (urlString, artwork)
                target.updateNowPlayingInfo()
            }
        }
    }
}
