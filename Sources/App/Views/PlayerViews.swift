import AVKit
import SwiftUI
import UIKit

// MARK: - Dual-Mode Mini Player Bar (Apple Podcasts Style)

public enum MiniPlayerStyle {
    case nativeAccessory
    case legacyOverlay
}

public struct MiniPlayerBar: View {
    @ObservedObject var vm: MainViewModel
    public let style: MiniPlayerStyle

    public init(vm: MainViewModel, style: MiniPlayerStyle = .legacyOverlay) {
        self.vm = vm
        self.style = style
    }

    public var body: some View {
        if let track = vm.playingTrack {
            switch style {
            case .nativeAccessory:
                #if compiler(>=6.2)
                if #available(iOS 26.0, *) {
                    NativeAccessoryMiniPlayer(vm: vm, track: track)
                } else {
                    LegacyGlassMiniPlayer(vm: vm, track: track)
                }
                #else
                LegacyGlassMiniPlayer(vm: vm, track: track)
                #endif
            case .legacyOverlay:
                LegacyGlassMiniPlayer(vm: vm, track: track)
            }
        }
    }
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
private struct NativeAccessoryMiniPlayer: View {
    @ObservedObject var vm: MainViewModel
    let track: Track
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.palette) private var palette
    @State private var lastKnownPlacementIsInline: Bool?

    private var placementIsInline: Bool? {
        placement.map { $0 == .inline }
    }

    private var isInline: Bool {
        placementIsInline ?? lastKnownPlacementIsInline ?? false
    }

    var body: some View {
        HStack(spacing: isInline ? 8 : 11) {
            CoverImage(urlString: track.coverUrl, size: isInline ? 28 : 40, cornerRadius: isInline ? 6 : 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(isInline ? .caption.weight(.semibold) : .system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                if !isInline {
                    MiniPlayerSubtitle(
                        album: track.album,
                        resolving: vm.playbackResolving,
                        progress: vm.progress
                    )
                }
            }

            Spacer(minLength: 4)

            if vm.playbackResolving {
                ProgressView()
                    .scaleEffect(isInline ? 0.78 : 0.88)
                    .frame(width: 32, height: 32)
            } else {
                MiniPlayerToggleButton(progress: vm.progress, compact: isInline) {
                    vm.togglePlayback()
                }
            }

            if !isInline {
                Button {
                    vm.skipBy(deltaMs: 30_000)
                } label: {
                    Image(systemName: "goforward.30")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.90))
                .accessibilityLabel("快进 30 秒")
            }
        }
        .padding(.horizontal, isInline ? 10 : 14)
        .padding(.vertical, isInline ? 4 : 6)
        .contentShape(Rectangle())
        .onTapGesture {
            openPlayer()
        }
        .onChange(of: placementIsInline, initial: true) { _, newValue in
            if let newValue { lastKnownPlacementIsInline = newValue }
        }
    }

    private func openPlayer() {
        withAnimation(AppAnimation.nowPlayingCurve) {
            vm.playerOpen = true
        }
    }
}
#endif

private struct LegacyGlassMiniPlayer: View {
    @ObservedObject var vm: MainViewModel
    let track: Track
    @Environment(\.palette) private var palette
    @State private var dragLift: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                CoverImage(urlString: track.coverUrl, size: 42, cornerRadius: 9)
                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    MiniPlayerSubtitle(
                        album: track.album,
                        resolving: vm.playbackResolving,
                        progress: vm.progress
                    )
                }

                Spacer(minLength: 4)

                if vm.playbackResolving {
                    ProgressView()
                        .frame(width: 34, height: 34)
                } else {
                    MiniPlayerToggleButton(progress: vm.progress, compact: false) {
                        vm.togglePlayback()
                    }
                }

                Button {
                    vm.skipBy(deltaMs: 30_000)
                } label: {
                    Image(systemName: "goforward.30")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.88))
                .accessibilityLabel("快进 30 秒")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            MiniPlayerProgressLine(progress: vm.progress)
                .padding(.horizontal, 18)
                .padding(.bottom, 3)
        }
        .compatGlass(interactive: true, in: Capsule(style: .continuous))
        .shadow(color: .black.opacity(palette.isDark ? 0.34 : 0.10), radius: 12, y: 5)
        .padding(.horizontal, 16)
        .offset(y: dragLift)
        .contentShape(Capsule(style: .continuous))
        .onTapGesture {
            withAnimation(AppAnimation.nowPlayingCurve) {
                vm.playerOpen = true
            }
        }
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    if value.translation.height < 0 {
                        dragLift = max(-18, value.translation.height * 0.35)
                    }
                }
                .onEnded { value in
                    withAnimation(AppAnimation.snappy) {
                        dragLift = 0
                    }
                    if value.translation.height < -28 || value.predictedEndTranslation.height < -60 {
                        withAnimation(AppAnimation.nowPlayingCurve) {
                            vm.playerOpen = true
                        }
                    }
                }
        )
    }
}

private struct MiniPlayerProgressLine: View {
    @ObservedObject var progress: PlaybackProgressStore
    @Environment(\.palette) private var palette

    var body: some View {
        let ratio: Double = progress.durationMs > 0
            ? max(0, min(1, Double(progress.positionMs) / Double(progress.durationMs)))
            : 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(palette.primary)
                    .frame(width: max(0, geo.size.width * ratio))
            }
        }
        .frame(height: 2.5)
    }
}

private struct MiniPlayerSubtitle: View {
    let album: String
    let resolving: Bool
    @ObservedObject var progress: PlaybackProgressStore
    @Environment(\.palette) private var palette

    var body: some View {
        let text: String = {
            if resolving { return "正在缓冲…" }
            if progress.durationMs > 0 && progress.positionMs < progress.durationMs {
                let rem = Formatters.remainingMinutesLabel(positionMs: progress.positionMs, durationMs: progress.durationMs)
                return album.isEmpty ? "还剩 \(rem)" : "\(album) · \(rem)"
            }
            let prefix = album.isEmpty ? "播客声音" : album
            return progress.isPlaying ? prefix : "\(prefix) · 已暂停"
        }()
        Text(text)
            .font(.caption)
            .foregroundStyle(palette.textSecondary)
            .lineLimit(1)
    }
}

private struct MiniPlayerToggleButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let compact: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Image(systemName: progress.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: compact ? 16 : 20, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
        .accessibilityLabel(progress.isPlaying ? "暂停" : "播放")
    }
}

// MARK: - Full Screen Player Sheet (Apple Podcasts 1:1 Layout + Ambient Blurred Artwork Backdrop)

public struct PlayerFullSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    @State private var artworkColors: ArtworkColors = .fallback
    @State private var dragOffsetY: CGFloat = 0
    @State private var showSpeedSheet = false
    @State private var showSleepSheet = false
    @State private var showTrimSheet = false
    @State private var showEffectSheet = false
    @State private var showQueueSheet = false
    @State private var showDownloadQualitySheet = false

    private var sheetScheme: ColorScheme {
        palette.isDark ? .dark : .light
    }

    private var isSubscribedCurrentAlbum: Bool {
        guard let aid = vm.playingTrack?.albumKey, !aid.isEmpty else { return false }
        return vm.subscribedAlbumIds.contains(aid)
    }

    private var currentSourceBadge: String {
        switch vm.playingSourceProvider {
        case .tingyou: return "听友源"
        case .rss: return "RSS · 直链"
        case .local: return "本地离线"
        case .ximalaya:
            return vm.playingQuality.isEmpty
                ? Formatters.quality(vm.qualitySetting)
                : Formatters.quality(vm.playingQuality)
        }
    }

    public var body: some View {
        ZStack {
            ambientBackground.ignoresSafeArea()

            GeometryReader { geo in
                let safeWidth = max(168, geo.size.width)
                let safeHeight = max(240, geo.size.height)
                let artSize = max(160, min(safeWidth - 56, max(210, safeHeight * 0.40), 344))

                VStack(spacing: 0) {
                    // Apple Podcasts minimalist top grabber (tap or swipe down to close)
                    Button {
                        withAnimation(AppAnimation.snappy) {
                            vm.playerOpen = false
                        }
                    } label: {
                        VStack {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.36))
                                .frame(width: 38, height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收起播放器")

                    Spacer(minLength: 10)

                    PlayerArtworkView(
                        coverUrl: vm.playingTrack?.coverUrl,
                        size: artSize,
                        entries: vm.danmakuEntries,
                        danmakuEnabled: vm.danmakuEnabled,
                        progress: vm.progress,
                        onImageLoaded: { img in
                            if let key = vm.playingTrack?.coverUrl, !key.isEmpty {
                                let extracted = ArtworkPalette.extract(from: img, cacheKey: key)
                                if extracted != artworkColors {
                                    withAnimation(.easeInOut(duration: 0.8)) {
                                        artworkColors = extracted
                                    }
                                }
                            }
                        }
                    )

                    Spacer(minLength: 20)

                    VStack(spacing: 0) {
                        trackMetaSection

                        Spacer(minLength: 18)
                            .frame(maxHeight: 28)

                        ApplePodcastsProgressRow(
                            progress: vm.progress,
                            badgeText: currentSourceBadge,
                            onTapBadge: { showEffectSheet = true },
                            onSeek: { targetMs in
                                vm.seekTo(positionMs: targetMs)
                            }
                        )

                        Spacer(minLength: 22)
                            .frame(maxHeight: 34)

                        mainTransportRow

                        Spacer(minLength: 24)
                            .frame(maxHeight: 38)

                        ApplePodcastsVolumeRow(
                            volume: Binding(
                                get: { Double(vm.playVolume) },
                                set: { vm.setVolume(Float($0)) }
                            )
                        )

                        Spacer(minLength: 18)
                            .frame(maxHeight: 28)

                        bottomUtilityRow
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, max(12, geo.safeAreaInsets.bottom > 0 ? 8 : 18))
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .offset(y: dragOffsetY)

            if let toast = vm.toastMessage {
                VStack {
                    ToastBanner(message: toast)
                        .padding(.top, 52)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.quick, value: vm.toastMessage)
        .preferredColorScheme(.dark)
        .onAppear {
            syncCachedArtworkColors()
        }
        .onChange(of: vm.playingTrack?.coverUrl) { _ in
            syncCachedArtworkColors()
        }
        .simultaneousGesture(dismissSwipeGesture)
        .sheet(isPresented: $showSpeedSheet) {
            SpeedSheet(vm: vm)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.height(275)])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showSleepSheet) {
            SleepTimerSheet(vm: vm, progress: vm.progress)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.height(540), .large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showTrimSheet) {
            TrimSheet(vm: vm)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showEffectSheet) {
            EffectSheet(vm: vm)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showQueueSheet) {
            PlaybackListSheet(vm: vm)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.fraction(0.74), .large])
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $vm.commentsOpen) {
            CommentsSheet(vm: vm)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog("选择下载音质", isPresented: $showDownloadQualitySheet, titleVisibility: .visible) {
            if let track = vm.playingTrack {
                Button("跟随播放设置（\(Formatters.quality(vm.qualitySetting))）") {
                    vm.downloadTracks([track], quality: nil)
                }
                Button("高清 · AAC 128k") { vm.downloadTracks([track], quality: "m4a_128") }
                Button("标准 · AAC 64k") { vm.downloadTracks([track], quality: "m4a_64") }
                Button("省流 · MP3 64k") { vm.downloadTracks([track], quality: "mp3_64") }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func syncCachedArtworkColors() {
        if let key = vm.playingTrack?.coverUrl, !key.isEmpty, let cached = ArtworkPalette.cached(for: key) {
            withAnimation(.easeInOut(duration: 0.6)) {
                artworkColors = cached
            }
        }
    }

    private var dismissSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .global)
            .onChanged { value in
                guard value.startLocation.y < 380,
                      value.translation.height > 12,
                      value.translation.height > abs(value.translation.width) * 1.4 else { return }
                dragOffsetY = value.translation.height * 0.65
            }
            .onEnded { value in
                guard dragOffsetY > 0 else { return }
                if value.translation.height > 110 || value.predictedEndTranslation.height > 240 {
                    withAnimation(AppAnimation.snappy) {
                        dragOffsetY = 0
                        vm.playerOpen = false
                    }
                } else {
                    withAnimation(AppAnimation.spring) {
                        dragOffsetY = 0
                    }
                }
            }
    }

    // MARK: - Ambient Backdrop

    private var ambientBackground: some View {
        Group {
            if palette.isDark && palette.isOled {
                Color.black
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            artworkColors.primary.opacity(0.95),
                            artworkColors.secondary.opacity(0.90),
                            Color(white: 0.08),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [
                            artworkColors.primary.opacity(0.55),
                            Color.clear,
                        ],
                        center: UnitPoint(x: 0.5, y: 0.25),
                        startRadius: 24,
                        endRadius: 360
                    )
                    Color.black.opacity(0.24)
                }
                .animation(.easeInOut(duration: 0.8), value: artworkColors)
            }
        }
    }

    // MARK: - Left-Aligned Track Meta + Right "..." Circle Menu

    private var trackMetaSection: some View {
        let track = vm.playingTrack
        let episodeHint: String = {
            if let ep = track?.officialPosition ?? track?.orderNo ?? track?.episode {
                return "第 \(ep) 集"
            }
            return currentSourceBadge
        }()

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(episodeHint)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.60))

                    if vm.forcePlaybackEnabled {
                        Text("防打断")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.20)))
                    }
                }

                MarqueeText(
                    text: track?.title ?? "未在播放",
                    font: UIFont.systemFont(ofSize: 20, weight: .bold),
                    color: UIColor.white
                )
                .frame(height: 26)

                if let track {
                    HStack(spacing: 6) {
                        Button {
                            if !track.albumKey.isEmpty {
                                let seed = try? Album(
                                    rawId: track.albumKey,
                                    title: track.album,
                                    artist: track.artist,
                                    artistUid: track.artistUid,
                                    coverUrl: track.coverUrl
                                )
                                vm.playerOpen = false
                                vm.openAlbum(albumId: track.albumKey, seed: seed)
                            }
                        } label: {
                            Text(track.album.isEmpty ? "播客声音" : track.album)
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.74))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)

                        if !track.artist.isEmpty && !track.isCustomStream {
                            Text("·")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.45))

                            Button {
                                vm.playerOpen = false
                                vm.openAuthor(uid: track.artistUid, name: track.artist)
                            } label: {
                                Text(track.artist)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.84))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            moreActionsMenu
        }
    }

    private var moreActionsMenu: some View {
        let track = vm.playingTrack
        let dl = track.flatMap { vm.downloadTask(for: $0.id) }

        return Menu {
            // 强制持续播放快捷开关
            Button {
                vm.setForcePlaybackEnabled(!vm.forcePlaybackEnabled)
                vm.showToast(vm.forcePlaybackEnabled ? "已开启强制防打断播放" : "已关闭强制防打断播放")
            } label: {
                Label(
                    vm.forcePlaybackEnabled ? "关闭强制防打断播放" : "开启强制防打断播放",
                    systemImage: vm.forcePlaybackEnabled ? "speaker.badge.exclamationmark.fill" : "speaker.badge.exclamationmark"
                )
            }

            Divider()

            if let track {
                if !track.isCustomStream {
                    Button {
                        vm.toggleFavorite(track)
                    } label: {
                        Label(
                            vm.isPlayingTrackFavorited ? "取消喜欢" : "喜欢此声音",
                            systemImage: vm.isPlayingTrackFavorited ? "heart.slash" : "heart"
                        )
                    }
                }

                if !track.albumKey.isEmpty && !track.isCustomStream {
                    Button {
                        vm.setSubscribed(albumId: track.albumKey, subscribed: !isSubscribedCurrentAlbum)
                    } label: {
                        Label(
                            isSubscribedCurrentAlbum ? "取消订阅专辑" : "订阅专辑",
                            systemImage: isSubscribedCurrentAlbum ? "checkmark.circle.fill" : "plus.circle"
                        )
                    }
                }

                Button {
                    vm.saveCurrentBookmark()
                } label: {
                    Label("添加声音书签", systemImage: "bookmark")
                }

                Button {
                    if let dl, dl.state == .failed {
                        vm.container.downloads.retry(id: dl.id)
                    } else if dl == nil {
                        if track.isCustomStream {
                            vm.downloadTracks([track], quality: "rss_audio")
                        } else {
                            showDownloadQualitySheet = true
                        }
                    }
                } label: {
                    let dlLabel = dl?.state == .done ? "已离线下载" : (dl?.state == .running ? "正在下载…" : "离线下载本集")
                    Label(dlLabel, systemImage: dl?.state == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                }
                .disabled(dl != nil && dl?.state != .failed)
            }

            Divider()

            Button {
                showEffectSheet = true
            } label: {
                let eff = vm.effectPreset == .off ? "音效预设与播放源" : "音效 · \(vm.effectPreset.label)"
                Label(eff, systemImage: "waveform")
            }

            if vm.playingSourceProvider != .local && vm.playingSourceProvider != .rss {
                if !(vm.sourceStrategy == .ximalayaOnly && vm.playingSourceProvider == .ximalaya) {
                    Button {
                        vm.switchCurrentTrackSource()
                    } label: {
                        Label(
                            vm.playingSourceProvider == .tingyou ? "切回喜马拉雅主源" : "切换至听友备用源",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                }
            }

            Button {
                showTrimSheet = true
            } label: {
                Label(vm.skipTrimEnabled ? "跳过头尾（已开）" : "跳过头尾设置", systemImage: "chevron.right.2")
            }

            if vm.playingTrack?.isCustomStream != true {
                Button {
                    vm.setDanmakuEnabled(!vm.danmakuEnabled)
                    vm.showToast(vm.danmakuEnabled ? "已开启封面弹幕" : "已关闭封面弹幕")
                } label: {
                    Label(
                        vm.danmakuEnabled ? "关闭封面弹幕" : "开启封面弹幕",
                        systemImage: vm.danmakuEnabled ? "captions.bubble.fill" : "captions.bubble"
                    )
                }
            }

            if let track, !track.albumKey.isEmpty {
                Divider()
                Button {
                    let seed = try? Album(
                        rawId: track.albumKey,
                        title: track.album,
                        artist: track.artist,
                        artistUid: track.artistUid,
                        coverUrl: track.coverUrl
                    )
                    vm.playerOpen = false
                    vm.openAlbum(albumId: track.albumKey, seed: seed)
                } label: {
                    Label("前往节目详情", systemImage: "rectangle.stack")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(0.18)))
        }
        .accessibilityLabel("更多播放器选项")
    }

    // MARK: - Apple Podcasts 5-Button Main Transport Row (1.5× · ↺15 · ▶ · ↻30 · ☾)

    private var mainTransportRow: some View {
        let speedText: String = {
            let rounded = (vm.playSpeed * 10).rounded() / 10
            if abs(rounded - rounded.rounded()) < 0.01 {
                return String(format: "%.0f×", rounded)
            }
            return String(format: "%.1f×", rounded)
        }()

        return HStack(spacing: 0) {
            // 1. 倍速（无高亮背景框，纯净白色文字）
            Button {
                showSpeedSheet = true
            } label: {
                Text(speedText)
                    .font(.system(size: 17, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.92))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
            .accessibilityLabel("倍速 \(speedText)")

            // 2. 后退 15 秒
            Button {
                vm.skipBy(deltaMs: -15_000)
            } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))
            .accessibilityLabel("后退 15 秒")

            // 3. 播放 / 暂停（Apple 播客纯白大图标）
            PlayerPlayPauseButton(progress: vm.progress, resolving: vm.playbackResolving) {
                vm.togglePlayback()
            }
            .frame(maxWidth: .infinity)

            // 4. 前进 30 秒
            Button {
                vm.skipBy(deltaMs: 30_000)
            } label: {
                Image(systemName: "goforward.30")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))
            .accessibilityLabel("前进 30 秒")

            // 5. 定时关闭（☾）
            SleepTransportButton(
                progress: vm.progress,
                remainingTracks: vm.sleepRemainingTracks
            ) {
                showSleepSheet = true
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Apple Podcasts Minimal Bottom Utility Row

    private var bottomUtilityRow: some View {
        HStack(spacing: 0) {
            // 1. 评论 / 弹幕
            Button {
                vm.openComments()
            } label: {
                Image(systemName: "quote.bubble")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    vm.setDanmakuEnabled(!vm.danmakuEnabled)
                    vm.showToast(vm.danmakuEnabled ? "已开启封面弹幕" : "已关闭封面弹幕")
                }
            )
            .accessibilityLabel("评论")

            // 2. 上一集
            Button {
                vm.previousTrack()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
            .accessibilityLabel("上一集")

            // 3. 隔空播放 / 音频输出（原生 AVRoutePickerView）
            AirPlayRoutePicker()
                .frame(maxWidth: .infinity, maxHeight: 40)
                .accessibilityLabel("音频输出与隔空播放")

            // 4. 下一集
            Button {
                vm.nextTrack()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
            .accessibilityLabel("下一集")

            // 5. 播放列表
            Button {
                showQueueSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
            .accessibilityLabel("播放列表")
        }
    }
}

// MARK: - Isolated Apple Podcasts Player Subviews

private struct ApplePodcastsProgressRow: View {
    @ObservedObject var progress: PlaybackProgressStore
    let badgeText: String
    let onTapBadge: () -> Void
    let onSeek: (Int64) -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    var body: some View {
        let total = max(1.0, Double(progress.durationMs))
        let liveFraction = max(0, min(1, Double(progress.positionMs) / total))
        let fraction = isDragging ? dragFraction : liveFraction
        let displayPosMs = Int64(fraction * total)
        let remainingMs = max(0, progress.durationMs - displayPosMs)

        VStack(spacing: 8) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let barHeight: CGFloat = isDragging ? 11 : 6.5

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.22))
                        .frame(height: barHeight)

                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isDragging ? 0.96 : 0.78))
                        .frame(width: max(barHeight, width * fraction), height: barHeight)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if !isDragging {
                                withAnimation(AppAnimation.quick) { isDragging = true }
                            }
                            dragFraction = max(0, min(1, Double(val.location.x / width)))
                        }
                        .onEnded { val in
                            let finalFrac = max(0, min(1, Double(val.location.x / width)))
                            onSeek(Int64(finalFrac * total))
                            withAnimation(AppAnimation.quick) { isDragging = false }
                        }
                )
            }
            .frame(height: 22)

            HStack(alignment: .center) {
                Text(Formatters.durationMs(displayPosMs))
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.60))

                Spacer()

                Button(action: onTapBadge) {
                    Text(badgeText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)

                Spacer()

                Text("-\(Formatters.durationMs(remainingMs))")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.60))
            }
        }
    }
}

private struct ApplePodcastsVolumeRow: View {
    @Binding var volume: Double
    @State private var isDragging = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.58))

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let barHeight: CGFloat = isDragging ? 10 : 6
                let clamped = max(0, min(1, volume))

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.22))
                        .frame(height: barHeight)

                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isDragging ? 0.96 : 0.78))
                        .frame(width: max(barHeight, width * clamped), height: barHeight)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if !isDragging {
                                withAnimation(AppAnimation.quick) { isDragging = true }
                            }
                            volume = max(0, min(1, Double(val.location.x / width)))
                        }
                        .onEnded { val in
                            volume = max(0, min(1, Double(val.location.x / width)))
                            withAnimation(AppAnimation.quick) { isDragging = false }
                        }
                )
            }
            .frame(height: 22)

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.58))
        }
    }
}

private struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = UIColor.white.withAlphaComponent(0.76)
        picker.activeTintColor = UIColor.white
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

private struct PlayerArtworkView: View {
    let coverUrl: String?
    let size: CGFloat
    let entries: [DanmakuEntry]
    let danmakuEnabled: Bool
    @ObservedObject var progress: PlaybackProgressStore
    let onImageLoaded: (UIImage) -> Void

    var body: some View {
        ZStack {
            CoverImage(urlString: coverUrl, size: size, cornerRadius: 14, onImageLoaded: onImageLoaded)
                .overlay {
                    if danmakuEnabled && !entries.isEmpty {
                        CoverDanmakuCanvas(entries: entries, isPlaying: progress.isPlaying)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                )
                .shadow(
                    color: .black.opacity(progress.isPlaying ? 0.42 : 0.22),
                    radius: progress.isPlaying ? 26 : 12,
                    y: progress.isPlaying ? 14 : 6
                )
                .scaleEffect(progress.isPlaying ? 1.0 : 0.93)
                .animation(AppAnimation.nowPlayingCurve, value: progress.isPlaying)
        }
        .frame(height: size + 8)
    }
}

private struct PlayerPlayPauseButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let resolving: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if resolving {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.25)
                } else {
                    Image(systemName: progress.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 42, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(x: progress.isPlaying ? 0 : 2)
                }
            }
            .frame(width: 66, height: 66)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
        .accessibilityLabel(progress.isPlaying ? "暂停" : "播放")
    }
}

private struct SleepTransportButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let remainingTracks: Int
    let action: () -> Void

    var body: some View {
        let activeLabel: String? = {
            if remainingTracks == 1 { return "1集" }
            if remainingTracks > 1 { return "\(remainingTracks)集" }
            if progress.sleepRemainingSeconds > 0 {
                let mins = max(1, (progress.sleepRemainingSeconds + 59) / 60)
                return "\(mins)分"
            }
            return nil
        }()

        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: activeLabel != nil ? "moon.zzz.fill" : "moon.fill")
                    .font(.system(size: 20, weight: .medium))
                if let activeLabel {
                    Text(activeLabel)
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(activeLabel != nil ? Color.white : Color.white.opacity(0.84))
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.90))
        .accessibilityLabel("定时关闭")
    }
}

// MARK: - Single-Pass Metal Canvas Danmaku (Zero View-Tree Diff)

private struct CoverDanmakuCanvas: View {
    let entries: [DanmakuEntry]
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let lanes = size.height >= 220 ? 4 : 3
                let laneHeight = (size.height * 0.82) / CGFloat(lanes)
                let topPad = size.height * 0.09
                let count = min(entries.count, lanes * 2)
                for idx in 0..<count {
                    let entry = entries[idx]
                    let lane = idx % lanes
                    let cycle = 10.5 + Double(lane) * 1.4
                    let phase = ((t + Double(idx) * 3.1).truncatingRemainder(dividingBy: cycle)) / cycle
                    let textView = Text(entry.text)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white)
                    let resolved = ctx.resolve(textView)
                    let textSize = resolved.measure(in: CGSize(width: 240, height: 22))
                    let pillW = textSize.width + (entry.highlighted ? 24 : 16)
                    let pillH: CGFloat = 22
                    let totalTravel = size.width + pillW + 24
                    let x = size.width + 12 - CGFloat(phase) * totalTravel
                    if x + pillW < -4 || x > size.width + 4 { continue }
                    let y = topPad + CGFloat(lane) * laneHeight

                    let rect = CGRect(x: x, y: y, width: pillW, height: pillH)
                    let path = Path(roundedRect: rect, cornerRadius: pillH / 2)
                    ctx.fill(path, with: .color(.black.opacity(entry.highlighted ? 0.50 : 0.36)))
                    ctx.stroke(path, with: .color(.white.opacity(entry.highlighted ? 0.25 : 0.14)), lineWidth: 0.7)

                    var textX = x + 8
                    if entry.highlighted {
                        let dot = CGRect(x: x + 8, y: y + (pillH - 5) / 2, width: 5, height: 5)
                        ctx.fill(Path(ellipseIn: dot), with: .color(Color(argb: 0xFFFFD166)))
                        textX += 8
                    }
                    ctx.draw(resolved, at: CGPoint(x: textX + textSize.width / 2, y: y + pillH / 2), anchor: .center)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Speed Ruler Sheet

private struct SpeedSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    // 0.5 ... 3.0 in 0.1 increments (26 ticks)
    private let tickValues: [Float] = stride(from: 5, through: 30, by: 1).map { Float($0) / 10.0 }
    private let quickPresets: [Float] = [0.5, 1.0, 1.5, 2.0, 2.5]
    @State private var localSpeed: Float = 1.0
    @State private var lastHapticTick: Int = -1

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text(String(format: "倍速播放 × %.1f", localSpeed))
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)

                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(palette.primary)
            }
            .padding(.top, 18)
            .padding(.bottom, 10)

            GeometryReader { geo in
                let count = tickValues.count
                let paddingX: CGFloat = 22
                let usableW = max(1, geo.size.width - paddingX * 2)
                let stepW = usableW / CGFloat(max(1, count - 1))
                let activeIdx = max(0, min(count - 1, Int(((localSpeed - 0.5) * 10.0).rounded())))

                ZStack(alignment: .topLeading) {
                    ForEach(0..<count, id: \.self) { idx in
                        let val = tickValues[idx]
                        let isMajor = idx % 5 == 0
                        let isActive = idx == activeIdx
                        let x = paddingX + CGFloat(idx) * stepW

                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(isActive ? palette.primary : palette.outline.opacity(isMajor ? 0.85 : 0.45))
                                .frame(
                                    width: isActive ? 3 : (isMajor ? 2 : 1.5),
                                    height: isActive ? 32 : (isMajor ? 24 : 16)
                                )
                                .frame(height: 34, alignment: .center)

                            if isMajor {
                                Text(String(format: "%.1f", val))
                                    .font(.system(size: 11, weight: isActive ? .semibold : .regular).monospacedDigit())
                                    .foregroundStyle(isActive ? palette.primary : palette.textSecondary)
                            }
                        }
                        .frame(width: 28)
                        .position(x: x, y: 28)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let raw = (val.location.x - paddingX) / stepW
                            let idx = max(0, min(count - 1, Int(raw.rounded())))
                            let chosen = tickValues[idx]
                            if idx != lastHapticTick {
                                lastHapticTick = idx
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                            localSpeed = chosen
                            vm.setSpeed(chosen)
                        }
                )
            }
            .frame(height: 60)

            HStack(spacing: 0) {
                ForEach(quickPresets, id: \.self) { val in
                    let selected = abs(localSpeed - val) < 0.04
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        localSpeed = val
                        vm.setSpeed(val)
                    } label: {
                        Text(String(format: "%.1f倍", val))
                            .font(.system(size: 13, weight: selected ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(selected ? palette.primary : palette.textPrimary)
                            .frame(width: 54, height: 54)
                            .background(
                                Circle()
                                    .stroke(selected ? palette.primary : palette.outline.opacity(0.6), lineWidth: selected ? 1.5 : 0.8)
                            )
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.92))
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 16)

            Divider()

            Button {
                dismiss()
            } label: {
                Text("完成")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(palette.card.ignoresSafeArea())
        .onAppear {
            localSpeed = vm.playSpeed
            lastHapticTick = Int(((vm.playSpeed - 0.5) * 10.0).rounded())
        }
    }
}

// MARK: - Sleep Timer Sheet

private struct SleepTimerSheet: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject var progress: PlaybackProgressStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var showCustomAlert = false
    @State private var customMinutes: String = ""

    private let minuteOptions = [10, 20, 30, 60, 90]

    private var isOff: Bool {
        vm.sleepRemainingTracks == 0 && progress.sleepRemainingSeconds <= 0
    }

    private var isCustomMinutesSelected: Bool {
        vm.sleepRemainingTracks == 0 &&
            progress.sleepRemainingSeconds > 0 &&
            !minuteOptions.contains(vm.sleepSelectedMinutes)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("睡眠定时")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .padding(.vertical, 14)

            Divider().opacity(0.6)

            ScrollView {
                VStack(spacing: 0) {
                    radioRow(title: "不开启", selected: isOff) {
                        vm.cancelSleepTimer()
                        dismiss()
                    }
                    radioRow(title: "当前单集结束时", selected: vm.sleepRemainingTracks == 1) {
                        vm.setSleepAfterTracks(1)
                        dismiss()
                    }
                    radioRow(title: "播完 2 集声音", selected: vm.sleepRemainingTracks == 2) {
                        vm.setSleepAfterTracks(2)
                        dismiss()
                    }
                    radioRow(title: "播完 3 集声音", selected: vm.sleepRemainingTracks == 3) {
                        vm.setSleepAfterTracks(3)
                        dismiss()
                    }
                    ForEach(minuteOptions, id: \.self) { mins in
                        let selected = vm.sleepRemainingTracks == 0 &&
                            progress.sleepRemainingSeconds > 0 &&
                            vm.sleepSelectedMinutes == mins
                        radioRow(title: "\(mins) 分钟后", selected: selected) {
                            vm.setSleepTimer(minutes: mins)
                            dismiss()
                        }
                    }
                    radioRow(
                        title: isCustomMinutesSelected
                            ? "自定义（剩余 \(Formatters.durationSeconds(Double(progress.sleepRemainingSeconds)))）"
                            : "自定义分钟…",
                        selected: isCustomMinutesSelected
                    ) {
                        customMinutes = ""
                        showCustomAlert = true
                    }
                }
            }

            Divider()

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(palette.card.ignoresSafeArea())
        .alert("自定义定时关闭", isPresented: $showCustomAlert) {
            TextField("输入分钟数（1–1440）", text: $customMinutes)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if let m = Int(customMinutes.trimmingCharacters(in: .whitespaces)), m > 0 {
                    vm.setSleepTimer(minutes: min(m, 1440))
                    dismiss()
                }
            }
        } message: {
            Text("倒计时结束后将自动暂停当前音频播放。")
        }
    }

    private func radioRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack {
                    Text(title)
                        .font(.system(size: 15.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? palette.primary : palette.textPrimary)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.primary)
                    }
                }
                .padding(.horizontal, 20)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .padding(.horizontal, 16)
                .opacity(0.55)
        }
    }
}

private struct TrimSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var localIntro: Double = 15
    @State private var localOutro: Double = 15

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("启用跳过头尾", isOn: Binding(
                        get: { vm.skipTrimEnabled },
                        set: { vm.setSkipTrim(enabled: $0) }
                    ))
                    Picker("跳过模式", selection: Binding(
                        get: { vm.skipTrimMode },
                        set: { vm.setSkipTrim(enabled: vm.skipTrimEnabled, mode: $0) }
                    )) {
                        Text("智能（官方推荐优先）").tag("smart")
                        Text("手动设置秒数").tag("manual")
                    }
                    .pickerStyle(.segmented)
                }

                if let seg = vm.officialSkipSegment, seg.hasAnySkip {
                    Section("官方专辑推荐") {
                        HStack {
                            Text("推荐片头：\(seg.effectiveHeadMs / 1000) 秒 · 片尾：\(seg.effectiveTailMs / 1000) 秒")
                                .font(.footnote)
                            Spacer()
                            if vm.skipTrimMode == "manual" {
                                Button("套用") {
                                    localIntro = Double(seg.effectiveHeadMs / 1000)
                                    localOutro = Double(seg.effectiveTailMs / 1000)
                                    vm.setSkipTrim(
                                        enabled: true,
                                        intro: Int(localIntro),
                                        outro: Int(localOutro),
                                        mode: "manual"
                                    )
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section("片头 / 片尾秒数（手动与兜底）") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("跳过片头")
                            Spacer()
                            Text("\(Int(localIntro)) 秒").monospacedDigit().foregroundStyle(palette.primary)
                        }
                        Slider(value: $localIntro, in: 0...180, step: 1, onEditingChanged: { editing in
                            if !editing { vm.setSkipTrim(enabled: vm.skipTrimEnabled, intro: Int(localIntro)) }
                        })
                        .tint(palette.primary)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("跳过片尾")
                            Spacer()
                            Text("\(Int(localOutro)) 秒").monospacedDigit().foregroundStyle(palette.primary)
                        }
                        Slider(value: $localOutro, in: 0...180, step: 1, onEditingChanged: { editing in
                            if !editing { vm.setSkipTrim(enabled: vm.skipTrimEnabled, outro: Int(localOutro)) }
                        })
                        .tint(palette.primary)
                    }
                }
            }
            .onAppear {
                localIntro = Double(vm.introSkipSeconds)
                localOutro = Double(vm.outroSkipSeconds)
            }
            .navigationTitle("跳过头尾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}

public struct EffectSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var localStrength: Double = 50

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if vm.playingTrack != nil {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("当前线路：\(vm.playingSourceProvider.displayName)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                Text("策略：\(vm.sourceStrategy.label)")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            Spacer()
                            if vm.playingSourceProvider != .local && vm.playingSourceProvider != .rss {
                                if vm.sourceStrategy == .ximalayaOnly && vm.playingSourceProvider == .ximalaya {
                                    Text("已锁定喜马源")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                } else {
                                    Button(vm.playingSourceProvider == .tingyou ? "切回喜马源" : "切至听友源") {
                                        vm.switchCurrentTrackSource()
                                        dismiss()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.cardHigh))
                    }

                    if vm.effectPreset != .off {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("当前：\(vm.effectPreset.label)（\(Int(localStrength))%）")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Button("关闭音效") {
                                    vm.setEffect(preset: .off)
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                            Slider(value: $localStrength, in: 0...100, step: 1, onEditingChanged: { editing in
                                if !editing { vm.setEffect(preset: vm.effectPreset, strength: Int(localStrength)) }
                            })
                            .tint(palette.primary)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(palette.cardHigh))
                    }

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(EffectPreset.allCases) { preset in
                            let selected = vm.effectPreset == preset
                            Button {
                                if selected && preset != .off {
                                    vm.setEffect(preset: .off)
                                } else {
                                    vm.setEffect(preset: preset)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.label)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? palette.onPrimaryContainer : palette.textPrimary)
                                    Text(preset.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(selected ? palette.onPrimaryContainer.opacity(0.8) : palette.textSecondary)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(selected ? palette.primaryContainer : palette.cardHigh)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .background(palette.background.ignoresSafeArea())
            .onAppear { localStrength = Double(vm.effectStrength) }
            .navigationTitle("音效与播放源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

private struct CommentsSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let err = vm.commentsError {
                        VStack(spacing: 8) {
                            Text(err).font(.footnote).foregroundStyle(.red)
                            Button("重试") { vm.retryComments() }.buttonStyle(.bordered)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    }
                    if vm.comments.isEmpty && !vm.commentsLoading && vm.commentsError == nil {
                        Text("暂无评论")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }

                    ForEach(Array(vm.comments.enumerated()), id: \.element.id) { idx, c in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                CoverImage(urlString: c.avatarUrl, size: 34, cornerRadius: 17)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.nickname.isEmpty ? "匿名听友" : c.nickname)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    if c.hasTime {
                                        Text(c.createdAt)
                                            .font(.caption2)
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                }
                                Spacer()
                                HStack(spacing: 4) {
                                    Image(systemName: "hand.thumbsup")
                                    Text("\(c.likes)")
                                }
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                            }
                            Text(c.content)
                                .font(.subheadline)
                                .foregroundStyle(palette.textPrimary)

                            if let firstReply = c.replies.first {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(firstReply.nickname.isEmpty ? "听友" : firstReply.nickname)：\(firstReply.content)")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(3)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).fill(palette.cardHigh))
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(palette.cardHigh.opacity(0.6)))
                        .onAppear {
                            if idx >= vm.comments.count - 2 && vm.commentsHasMore {
                                vm.loadMoreComments()
                            }
                        }
                    }

                    if vm.commentsLoading {
                        HStack { Spacer(); ProgressView(); Spacer() }.padding()
                    }
                }
                .padding()
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("评论 · \(vm.commentsTotal) 条")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Playback List Sheet (播放列表 · 双向分页续载)

private struct PlaybackListSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var didInitialScroll = false
    @State private var allowTopAutoLoad = false

    private var displayedTracks: [Track] {
        let base = vm.visibleQueue
        return vm.queueReversed ? Array(base.reversed()) : base
    }

    private var isSubscribed: Bool {
        guard let aid = vm.playingTrack?.albumKey, !aid.isEmpty else { return false }
        return vm.subscribedAlbumIds.contains(aid)
    }

    var body: some View {
        VStack(spacing: 0) {
            albumHeader
            Divider().opacity(0.6)
            subControlBar
            Divider().opacity(0.5)

            ScrollViewReader { proxy in
                ScrollView {
                    let tracks = displayedTracks
                    LazyVStack(spacing: 0) {
                        if !vm.queueReversed && vm.hasPreviousQueueItems {
                            topLoaderRow(tracks: tracks, proxy: proxy)
                        } else if vm.queueReversed && vm.hasMoreQueueItems {
                            bottomLoaderRow
                        }

                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            let isCurrent = vm.playingTrack?.id == track.id
                            let dl = vm.downloadTask(for: track.id)

                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    if isCurrent {
                                        PlayingIndicator(isPlaying: vm.progress.isPlaying, color: UIColor(palette.primary))
                                            .frame(width: 18, height: 14)
                                    }

                                    Text(track.title)
                                        .font(.system(size: 15, weight: isCurrent ? .semibold : .regular))
                                        .foregroundStyle(isCurrent ? palette.primary : palette.textPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    Button {
                                        if dl == nil {
                                            vm.downloadTracks([track])
                                        }
                                    } label: {
                                        Image(systemName: dl?.state == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                                            .font(.system(size: 18))
                                            .foregroundStyle(dl?.state == .done ? palette.primary : palette.textSecondary.opacity(0.65))
                                            .frame(width: 30, height: 30)
                                    }
                                    .disabled(dl != nil)
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    vm.selectQueueTrack(track)
                                }

                                Divider()
                                    .padding(.leading, 16)
                                    .opacity(0.5)
                            }
                            .id(track.id)
                            .onAppear {
                                if !vm.queueReversed {
                                    if idx >= tracks.count - 5 && vm.hasMoreQueueItems && !vm.queueLoadingMore {
                                        vm.loadMoreQueueItems(step: 50)
                                    }
                                } else {
                                    if idx >= tracks.count - 5 && vm.hasPreviousQueueItems && !vm.queueLoadingPrevious {
                                        Task { await vm.loadPreviousQueueItems(step: 50) }
                                    }
                                }
                            }
                        }

                        if !vm.queueReversed {
                            bottomLoaderRow
                        } else if vm.hasPreviousQueueItems {
                            topLoaderRow(tracks: tracks, proxy: proxy)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .refreshable {
                    let anchorId = displayedTracks.first?.id
                    if !vm.queueReversed {
                        await vm.loadPreviousQueueItems(step: 50)
                    } else {
                        await vm.loadMoreQueueItemsAsync(step: 50)
                    }
                    if let anchorId {
                        proxy.scrollTo(anchorId, anchor: .top)
                    }
                }
                .onAppear {
                    vm.prepareQueueForPresentation()
                    if !didInitialScroll, let currentId = vm.playingTrack?.id {
                        didInitialScroll = true
                        DispatchQueue.main.async {
                            proxy.scrollTo(currentId, anchor: .top)
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            allowTopAutoLoad = true
                        }
                    } else {
                        allowTopAutoLoad = true
                    }
                }
                .onChange(of: vm.queueReversed) { _ in
                    if let currentId = vm.playingTrack?.id {
                        DispatchQueue.main.async {
                            proxy.scrollTo(currentId, anchor: .top)
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let currentId = vm.playingTrack?.id {
                        Button {
                            vm.prepareQueueForPresentation()
                            withAnimation(AppAnimation.snappy) {
                                proxy.scrollTo(currentId, anchor: .top)
                            }
                        } label: {
                            Image(systemName: "scope")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(palette.primary)
                                .frame(width: 40, height: 40)
                                .background(
                                    Circle()
                                        .fill(palette.card)
                                        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
                                )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.92))
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                    }
                }
            }

            Divider()

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(palette.card.ignoresSafeArea())
    }

    private var albumHeader: some View {
        let track = vm.playingTrack
        return HStack(spacing: 12) {
            Button {
                if let track, !track.albumKey.isEmpty {
                    let seed = try? Album(
                        rawId: track.albumKey,
                        title: track.album,
                        artist: track.artist,
                        artistUid: track.artistUid,
                        coverUrl: track.coverUrl
                    )
                    dismiss()
                    vm.playerOpen = false
                    vm.openAlbum(albumId: track.albumKey, seed: seed)
                }
            } label: {
                HStack(spacing: 12) {
                    CoverImage(urlString: track?.coverUrl, size: 48, cornerRadius: 10)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track?.album.isEmpty == false ? track!.album : "播放列表")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            if vm.queueDisplayTotal > 0 {
                                Text("共 \(vm.queueDisplayTotal) 集")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.textSecondary)
                            }
                            if let artist = track?.artist, !artist.isEmpty {
                                Text(artist)
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 6)

            if let aid = track?.albumKey, !aid.isEmpty, track?.isCustomStream != true {
                Button {
                    vm.setSubscribed(albumId: aid, subscribed: !isSubscribed)
                } label: {
                    Text(isSubscribed ? "已订阅" : "+ 订阅")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSubscribed ? palette.textSecondary : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule(style: .continuous)
                                .fill(isSubscribed ? palette.cardHigh : palette.primary)
                        )
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var subControlBar: some View {
        HStack {
            Button {
                vm.toggleQueueLoopMode()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: vm.queueLoopMode.icon)
                        .font(.system(size: 14, weight: .medium))
                    Text(vm.queueLoopMode.label)
                        .font(.system(size: 14, weight: .regular))
                }
                .foregroundStyle(palette.textSecondary)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                vm.toggleQueueReversed()
            } label: {
                HStack(spacing: 5) {
                    Text(vm.queueReversed ? "倒序" : "正序")
                        .font(.system(size: 14, weight: .regular))
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(palette.textSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    @ViewBuilder
    private func topLoaderRow(tracks: [Track], proxy: ScrollViewProxy) -> some View {
        Group {
            if vm.queueLoadingPrevious {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在加载更早 50 集…")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else {
                Button {
                    let anchorId = tracks.first?.id
                    Task {
                        await vm.loadPreviousQueueItems(step: 50)
                        if let anchorId {
                            proxy.scrollTo(anchorId, anchor: .top)
                        }
                    }
                } label: {
                    Text("下拉或点击加载更早 50 集")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .onAppear {
                    guard allowTopAutoLoad, !vm.queueLoadingPrevious else { return }
                    let anchorId = tracks.first?.id
                    Task {
                        await vm.loadPreviousQueueItems(step: 50)
                        if let anchorId {
                            proxy.scrollTo(anchorId, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var bottomLoaderRow: some View {
        if vm.queueLoadingMore {
            HStack(spacing: 8) {
                ProgressView()
                Text("正在加载后续 50 集…")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        } else if vm.hasMoreQueueItems {
            Button {
                vm.loadMoreQueueItems(step: 50)
            } label: {
                Text("继续加载后续 50 集")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.plain)
            .onAppear {
                vm.loadMoreQueueItems(step: 50)
            }
        } else if !vm.queueAll.isEmpty {
            Text("已显示全部内容（共 \(vm.queueDisplayTotal) 集）")
                .font(.caption2)
                .foregroundStyle(palette.textSecondary.opacity(0.65))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
        }
    }
}
