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

    private let player = AVPlayer()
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

    public func setBackgroundMode(_ inBackground: Bool) {
        isInBackground = inBackground
        if let item = player.currentItem {
            // Keep tight forward buffer in background (~12s ≈ ~200KB for 128kbps)
            // so AVPlayer never buffers a 40MB audiobook chapter into RAM.
            item.preferredForwardBufferDuration = inBackground ? 12.0 : 20.0
            item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
        }
        if inBackground {
            // Artwork is already pushed to MPNowPlayingInfoCenter; drop our local reference if idle
            if !isPlaying { cachedArtwork = nil }
        }
    }

    public override init() {
        super.init()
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
        NotificationCenter.default.removeObserver(self)
        endBackgroundTransition()
    }

    private func configureAudioSession() {
        audioSessionQueue.async { [weak self] in
            guard let self else { return }
            let session = AVAudioSession.sharedInstance()
            do {
                if !self.audioSessionConfigured {
                    try session.setCategory(.playback, mode: .spokenAudio, options: [.allowAirPlay, .allowBluetoothA2DP])
                    self.audioSessionConfigured = true
                }
                try session.setActive(true)
            } catch {
                // Best-effort activation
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
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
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
    }

    public func hasMedia() -> Bool {
        player.currentItem != nil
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

        // Release previous AVPlayerItem / decoder buffers eagerly
        if let previous = player.currentItem {
            previous.cancelPendingSeeks()
            previous.asset.cancelLoading()
        }
        actualAssetDurationMs = 0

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
        item.preferredForwardBufferDuration = isInBackground ? 12.0 : 20.0
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false

        statusObserver?.invalidate()
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            DispatchQueue.main.async {
                guard let self, self.player.currentItem === observedItem else { return }
                switch observedItem.status {
                case .readyToPlay:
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
                    if self.pendingSeekMs > 0 {
                        self.seekTo(positionMs: self.pendingSeekMs)
                    } else if self.wantsPlayback && !self.interrupted {
                        self.player.playImmediately(atRate: self.desiredSpeed)
                    }
                    self.player.volume = self.desiredVolume
                    self.endBackgroundTransition()
                    self.updateNowPlayingInfo()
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

    public func stop() {
        wantsPlayback = false
        pendingSeekMs = 0
        seeking = false
        seekSeq += 1
        actualAssetDurationMs = 0
        lastError = nil
        statusObserver?.invalidate()
        statusObserver = nil
        if let previous = player.currentItem {
            previous.cancelPendingSeeks()
            previous.asset.cancelLoading()
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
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
        DispatchQueue.main.async {
            switch type {
            case .began:
                self.interrupted = true
                self.player.pause()
                self.isPlaying = false
                self.updateNowPlayingInfo()
            case .ended:
                self.interrupted = false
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
