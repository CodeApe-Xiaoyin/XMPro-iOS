import SwiftUI
import UIKit

// MARK: - Dual-Mode Mini Player Bar (iOS 26 Native Accessory / iOS 16–25 Floating Glass)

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
        HStack(spacing: isInline ? 8 : 10) {
            CoverImage(urlString: track.coverUrl, size: isInline ? 28 : 38, cornerRadius: isInline ? 6 : 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(isInline ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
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
                    .frame(width: 30, height: 30)
            } else {
                MiniPlayerToggleButton(progress: vm.progress, compact: isInline) {
                    vm.togglePlayback()
                }
            }

            if !isInline {
                Button {
                    vm.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.textPrimary.opacity(0.82))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.90))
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
            HStack(spacing: 10) {
                CoverImage(urlString: track.coverUrl, size: 42, cornerRadius: 9)
                    .shadow(color: .black.opacity(0.14), radius: 3, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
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
                    withAnimation(AppAnimation.snappy) {
                        vm.stopPlayback()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.88))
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
        let prefix = album.isEmpty ? "喜马拉雅" : album
        let state = resolving ? "缓冲中…" : (progress.isPlaying ? "正在播放" : "已暂停")
        Text("\(prefix) · \(state)")
            .font(.caption2)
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
                .font(.system(size: compact ? 15 : 18, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.88))
    }
}

// MARK: - Full Screen Player Sheet (Ximalaya-Aligned Layout + Artwork-Ambient Backdrop)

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

    public var body: some View {
        ZStack {
            ambientBackground.ignoresSafeArea()

            GeometryReader { geo in
                let safeWidth = max(168, geo.size.width)
                let safeHeight = max(240, geo.size.height)
                let artSize = max(120, min(safeWidth - 48, max(210, safeHeight * 0.42), 356))

                VStack(spacing: 0) {
                    // Subtle pull-down indicator
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.28))
                        .frame(width: 36, height: 4)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    topBar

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

                    Spacer(minLength: 18)

                    VStack(spacing: 0) {
                        trackMetaSection

                        Spacer(minLength: 20)
                            .frame(maxHeight: 36)

                        upperActionRow

                        Spacer(minLength: 18)
                            .frame(maxHeight: 28)

                        XimalayaProgressRow(progress: vm.progress) { targetMs in
                            vm.seekTo(positionMs: targetMs)
                        } onSkipBackward: {
                            vm.skipBy(deltaMs: -15_000)
                        } onSkipForward: {
                            vm.skipBy(deltaMs: 30_000)
                        }

                        Spacer(minLength: 18)
                            .frame(maxHeight: 30)

                        bottomTransportRow
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, max(14, geo.safeAreaInsets.bottom > 0 ? 10 : 20))
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .offset(y: dragOffsetY)

            if let toast = vm.toastMessage {
                VStack {
                    ToastBanner(message: toast)
                        .padding(.top, 56)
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
                guard value.startLocation.y < 360,
                      value.translation.height > 12,
                      value.translation.height > abs(value.translation.width) * 1.4 else { return }
                dragOffsetY = value.translation.height * 0.65
            }
            .onEnded { value in
                guard dragOffsetY > 0 else { return }
                if value.translation.height > 120 || value.predictedEndTranslation.height > 260 {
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

    private var ambientBackground: some View {
        Group {
            if palette.isDark && palette.isOled {
                Color.black
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            artworkColors.primary,
                            artworkColors.secondary,
                            Color(white: 0.06),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [
                            artworkColors.primary.opacity(0.48),
                            Color.clear,
                        ],
                        center: UnitPoint(x: 0.5, y: 0.22),
                        startRadius: 20,
                        endRadius: 340
                    )
                    Color.black.opacity(0.22)
                }
                .animation(.easeInOut(duration: 0.8), value: artworkColors)
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                vm.playerOpen = false
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))

            Spacer()

            Button {
                showEffectSheet = true
            } label: {
                let qText: String = {
                    if vm.playingSourceProvider == .tingyou {
                        return "听友源"
                    }
                    if vm.playingSourceProvider == .local {
                        return "本地"
                    }
                    return vm.playingQuality.isEmpty ? Formatters.quality(vm.qualitySetting) : Formatters.quality(vm.playingQuality)
                }()
                let label = vm.effectPreset == .off ? "\(qText) · 音效" : "\(qText) · \(vm.effectPreset.label)"
                HStack(spacing: 5) {
                    Image(systemName: vm.playingSourceProvider == .tingyou ? "arrow.triangle.2.circlepath" : "waveform")
                        .font(.caption2.weight(.semibold))
                    Text(label)
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(Color.white.opacity(0.88))
                .padding(.horizontal, 13)
                .padding(.vertical, 6)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))

            Spacer()

            Button {
                vm.saveCurrentBookmark()
            } label: {
                Image(systemName: "bookmark")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
    }

    private var trackMetaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MarqueeText(
                text: vm.playingTrack?.title ?? "未在播放",
                font: UIFont.systemFont(ofSize: 21, weight: .bold),
                color: UIColor.white
            )
            .frame(height: 28)

            if let track = vm.playingTrack {
                HStack(spacing: 8) {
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
                        HStack(spacing: 3) {
                            Text(track.album.isEmpty ? "喜马拉雅声音" : track.album)
                                .font(.subheadline.weight(.regular))
                                .foregroundStyle(Color.white.opacity(0.74))
                                .lineLimit(1)
                            if !track.albumKey.isEmpty {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.white.opacity(0.55))
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if !track.albumKey.isEmpty {
                        Button {
                            vm.setSubscribed(albumId: track.albumKey, subscribed: !isSubscribedCurrentAlbum)
                        } label: {
                            Text(isSubscribedCurrentAlbum ? "已订阅" : "+ 订阅")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSubscribedCurrentAlbum ? Color.white.opacity(0.85) : Color.black.opacity(0.85))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSubscribedCurrentAlbum ? Color.white.opacity(0.18) : Color.white.opacity(0.92))
                                )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.94))
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if !track.artist.isEmpty {
                        Button {
                            vm.playerOpen = false
                            vm.openAuthor(uid: track.artistUid, name: track.artist)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "person.fill")
                                    .font(.system(size: 10))
                                Text(track.artist)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.white.opacity(0.80))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.94))
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var upperActionRow: some View {
        let speedText: String = {
            if abs(vm.playSpeed - 1.0) < 0.01 { return "1.0倍速" }
            let rounded = (vm.playSpeed * 10).rounded() / 10
            return String(format: "%.1f倍速", rounded)
        }()
        let dl = vm.playingTrack.flatMap { vm.downloadTask(for: $0.id) }
        let dlIcon = dl?.state == .done ? "checkmark.circle" : (dl?.state == .failed ? "arrow.clockwise.circle" : "arrow.down.circle")
        let dlLabel = dl?.state == .done ? "已下载" : (dl?.state == .running ? "下载中" : "下载")

        return HStack(spacing: 0) {
            // 1. 跳过头尾
            ximalayaToolItem(
                icon: "chevron.right.2",
                label: "跳过头尾",
                tint: vm.skipTrimEnabled ? Color.white : Color.white.opacity(0.76)
            ) {
                showTrimSheet = true
            } onLongPress: {
                vm.setSkipTrim(enabled: !vm.skipTrimEnabled)
                vm.showToast(vm.skipTrimEnabled ? "已开启跳过头尾" : "已关闭跳过头尾")
            }

            // 2. 下载
            ximalayaToolItem(
                icon: dlIcon,
                label: dlLabel,
                tint: dl?.state == .done ? palette.primary : Color.white.opacity(0.76)
            ) {
                guard vm.playingTrack != nil else { return }
                if let dl, dl.state == .failed {
                    vm.container.downloads.retry(id: dl.id)
                } else if dl == nil {
                    showDownloadQualitySheet = true
                }
            }

            // 3. 倍速 (NO highlight box — clean icon + text matching Ximalaya!)
            ximalayaToolItem(
                icon: "gauge.with.needle",
                label: speedText,
                tint: Color.white.opacity(0.78)
            ) {
                showSpeedSheet = true
            }

            // 4. 评论（长按开关封面弹幕）
            ximalayaToolItem(
                icon: "text.bubble",
                label: "评论",
                tint: Color.white.opacity(0.78)
            ) {
                vm.openComments()
            } onLongPress: {
                vm.setDanmakuEnabled(!vm.danmakuEnabled)
                vm.showToast(vm.danmakuEnabled ? "已开启封面弹幕" : "已关闭封面弹幕")
            }

            // 5. 喜欢
            ximalayaToolItem(
                icon: vm.isPlayingTrackFavorited ? "heart.fill" : "heart",
                label: "喜欢",
                tint: vm.isPlayingTrackFavorited ? Color(argb: 0xFFFF5E7E) : Color.white.opacity(0.78)
            ) {
                if let track = vm.playingTrack {
                    vm.toggleFavorite(track)
                }
            }
        }
    }

    private func ximalayaToolItem(
        icon: String,
        label: String,
        tint: Color,
        action: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
            Text(label)
                .font(.system(size: 11, weight: .regular))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .onTapGesture(perform: action)
        .onLongPressGesture {
            if let onLongPress { onLongPress() }
        }
    }

    private var bottomTransportRow: some View {
        HStack(spacing: 0) {
            // 1. 定时关闭
            SleepTransportButton(
                progress: vm.progress,
                remainingTracks: vm.sleepRemainingTracks
            ) {
                showSleepSheet = true
            }
            .frame(maxWidth: .infinity)

            // 2. 上一集
            Button {
                vm.previousTrack()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            // 3. 播放/暂停大白圆按钮
            PlayerPlayPauseButton(progress: vm.progress, resolving: vm.playbackResolving) {
                vm.togglePlayback()
            }
            .frame(maxWidth: .infinity)

            // 4. 下一集
            Button {
                vm.nextTrack()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            // 5. 播放列表
            Button {
                showQueueSheet = true
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "text.line.first.and.arrowtriangle.forward")
                        .font(.system(size: 20, weight: .regular))
                    Text("播放列表")
                        .font(.system(size: 11, weight: .regular))
                }
                .foregroundStyle(Color.white.opacity(0.84))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))
        }
    }
}

// MARK: - Isolated Player Subviews

private struct XimalayaProgressRow: View {
    @ObservedObject var progress: PlaybackProgressStore
    let onSeek: (Int64) -> Void
    let onSkipBackward: () -> Void
    let onSkipForward: () -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    var body: some View {
        let total = max(1.0, Double(progress.durationMs))
        let liveFraction = max(0, min(1, Double(progress.positionMs) / total))
        let fraction = isDragging ? dragFraction : liveFraction
        let displayPosMs = Int64(fraction * total)
        let timeLabel = "\(Formatters.durationMs(displayPosMs))/\(Formatters.durationMs(progress.durationMs))"

        HStack(spacing: 12) {
            Button(action: onSkipBackward) {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let pillWidth: CGFloat = min(98, max(78, width * 0.34))
                let usable = max(1, width - pillWidth)
                let pillX = usable * fraction

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.26))
                        .frame(height: isDragging ? 4.5 : 3)

                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.95))
                        .frame(width: max(4, pillX + pillWidth * 0.5), height: isDragging ? 4.5 : 3)

                    Text(timeLabel)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.black.opacity(0.86))
                        .frame(width: pillWidth, height: 22)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white)
                                .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
                        )
                        .offset(x: pillX)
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
            .frame(height: 28)

            Button(action: onSkipForward) {
                Image(systemName: "goforward.30")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))
        }
    }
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
            CoverImage(urlString: coverUrl, size: size, cornerRadius: 16, onImageLoaded: onImageLoaded)
                .overlay {
                    if danmakuEnabled && !entries.isEmpty {
                        CoverDanmakuCanvas(entries: entries, isPlaying: progress.isPlaying)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                )
                .shadow(
                    color: .black.opacity(progress.isPlaying ? 0.38 : 0.20),
                    radius: progress.isPlaying ? 22 : 10,
                    y: progress.isPlaying ? 12 : 6
                )
                .scaleEffect(progress.isPlaying ? 1.0 : 0.94)
                .animation(AppAnimation.nowPlayingCurve, value: progress.isPlaying)
        }
        .frame(height: size + 6)
    }
}

private struct PlayerPlayPauseButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let resolving: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.white)
                    .frame(width: 64, height: 64)
                    .shadow(color: .black.opacity(0.26), radius: 12, y: 5)
                if resolving {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: progress.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Color.black)
                        .offset(x: progress.isPlaying ? 0 : 2)
                }
            }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.90))
    }
}

private struct SleepTransportButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let remainingTracks: Int
    let action: () -> Void

    var body: some View {
        let label: String = {
            if remainingTracks == 1 { return "播完停" }
            if remainingTracks > 1 { return "播完\(remainingTracks)集" }
            if progress.sleepRemainingSeconds > 0 {
                let mins = max(1, (progress.sleepRemainingSeconds + 59) / 60)
                return "\(mins)分钟"
            }
            return "定时关闭"
        }()
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: "clock")
                    .font(.system(size: 20, weight: .regular))
                Text(label)
                    .font(.system(size: 11, weight: .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.white.opacity(0.84))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.90))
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

// MARK: - Ximalaya-Style Speed Ruler Sheet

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

            // Interactive tick ruler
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

            // 5 circular quick-select pills matching Ximalaya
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
                                    .stroke(selected ? palette.primary : palette.outline.opacity(0.6), lineWidth: selected ? 1.4 : 0.8)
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
                Text("取消")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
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

// MARK: - Ximalaya-Style Sleep Timer Radio Sheet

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
            ScrollView {
                VStack(spacing: 0) {
                    radioRow(title: "不开启", selected: isOff) {
                        vm.cancelSleepTimer()
                        dismiss()
                    }
                    radioRow(title: "播完当前声音", selected: vm.sleepRemainingTracks == 1) {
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
                            : "自定义",
                        selected: isCustomMinutesSelected
                    ) {
                        customMinutes = ""
                        showCustomAlert = true
                    }
                }
                .padding(.top, 6)
            }

            Divider()

            Button {
                dismiss()
            } label: {
                Text("关闭")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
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
                        .font(.system(size: 15.5, weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? palette.primary : palette.textPrimary)
                    Spacer()
                    ZStack {
                        Circle()
                            .stroke(selected ? palette.primary : palette.outline.opacity(0.8), lineWidth: 1.4)
                            .frame(width: 20, height: 20)
                        if selected {
                            Circle()
                                .fill(palette.primary)
                                .frame(width: 12, height: 12)
                        }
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
                            if vm.playingSourceProvider != .local {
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
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.card))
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
                                        .fill(selected ? palette.primaryContainer : palette.card)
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
            .navigationTitle("音效预设")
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
                        .background(RoundedRectangle(cornerRadius: 14).fill(palette.card))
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

// MARK: - Ximalaya-Style Playback List Sheet (播放列表 · 双向分页续载)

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
                        // Top bidirectional loader (scroll UP to load earlier episodes)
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

                        // Bottom bidirectional loader (scroll DOWN to load newer episodes)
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
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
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

            if let aid = track?.albumKey, !aid.isEmpty {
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
                    // Only trigger auto-prepend after initial scroll onto current track has settled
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
