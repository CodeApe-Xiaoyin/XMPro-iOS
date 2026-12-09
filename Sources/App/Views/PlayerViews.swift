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

// MARK: - Full Screen NowPlaying Sheet (Kumone Artwork-Ambient Stage)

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

    public var body: some View {
        ZStack {
            ambientBackground.ignoresSafeArea()

            GeometryReader { geo in
                let artSize = min(geo.size.width - 48, max(210, geo.size.height * 0.42), 360)

                VStack(spacing: 0) {
                    // Pull-down grabber handle
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.32))
                        .frame(width: 38, height: 4.5)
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

                    Spacer(minLength: 16)

                    VStack(spacing: 0) {
                        trackMetaRow

                        Spacer(minLength: 12)
                            .frame(maxHeight: 24)

                        NowPlayingScrubber(progress: vm.progress) { targetMs in
                            vm.seekTo(positionMs: targetMs)
                        }

                        Spacer(minLength: 14)
                            .frame(maxHeight: 28)

                        mainTransportControls

                        Spacer(minLength: 16)
                            .frame(maxHeight: 32)

                        toolActionsRow

                        Spacer(minLength: 12)
                            .frame(maxHeight: 24)

                        queueFooterBar
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, max(12, geo.safeAreaInsets.bottom > 0 ? 8 : 18))
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .offset(y: dragOffsetY)
        }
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
                .presentationDetents([.medium])
        }
        .sheet(isPresented: $showSleepSheet) {
            SleepTimerSheet(vm: vm, progress: vm.progress)
                .preferredColorScheme(sheetScheme)
                .tint(palette.primary)
                .presentationDetents([.medium])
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
            QueueSheet(vm: vm, artworkColors: artworkColors)
                .preferredColorScheme(.dark)
                .tint(.white)
                .presentationDetents([.fraction(0.55), .large])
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
                // Only engage on clear downward vertical drag from upper half of screen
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
                            Color(white: 0.05),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [
                            artworkColors.primary.opacity(0.50),
                            Color.clear,
                        ],
                        center: UnitPoint(x: 0.5, y: 0.18),
                        startRadius: 20,
                        endRadius: 340
                    )
                    Color.black.opacity(0.24)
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.90))

            Spacer()

            Button {
                showEffectSheet = true
            } label: {
                let qText = vm.playingQuality.isEmpty ? Formatters.quality(vm.qualitySetting) : Formatters.quality(vm.playingQuality)
                let label = vm.effectPreset == .off ? "\(qText) · 音效" : "\(qText) · \(vm.effectPreset.label)"
                HStack(spacing: 5) {
                    Image(systemName: "waveform")
                        .font(.caption2.weight(.semibold))
                    Text(label)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule(style: .continuous).fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.94))

            Spacer()

            if let track = vm.playingTrack {
                let dl = vm.downloadTask(for: track.id)
                Button {
                    if let dl, dl.state == .failed {
                        vm.container.downloads.retry(id: dl.id)
                    } else if dl == nil {
                        showDownloadQualitySheet = true
                    }
                } label: {
                    Image(systemName: dl?.state == .done ? "checkmark.circle.fill" : (dl?.state == .failed ? "arrow.clockwise.circle" : "arrow.down.circle"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(dl?.state == .done ? palette.primary : Color.white.opacity(0.85))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .disabled(dl?.state == .done || dl?.state == .running || dl?.state == .queued)
                .buttonStyle(PressableButtonStyle(scale: 0.90))
            } else {
                Spacer().frame(width: 40)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
    }

    private var trackMetaRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                MarqueeText(
                    text: vm.playingTrack?.title ?? "未在播放",
                    font: UIFont.systemFont(ofSize: 21, weight: .bold),
                    color: UIColor.white
                )
                .frame(height: 27)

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
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.white.opacity(0.75))
                                    .lineLimit(1)
                                if !track.albumKey.isEmpty {
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.white.opacity(0.52))
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        if !track.artist.isEmpty {
                            Button {
                                vm.playerOpen = false
                                vm.openAuthor(uid: track.artistUid, name: track.artist)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 10))
                                    Text(track.artist)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(Color.white.opacity(0.88))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.94))
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            if let track = vm.playingTrack {
                Button {
                    vm.toggleFavorite(track)
                } label: {
                    Image(systemName: vm.isPlayingTrackFavorited ? "heart.fill" : "heart")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(vm.isPlayingTrackFavorited ? Color(argb: 0xFFFF5E7E) : Color.white.opacity(0.75))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.88))
            }
        }
    }

    private var mainTransportControls: some View {
        HStack(spacing: 0) {
            Button {
                vm.skipBy(deltaMs: -10_000)
            } label: {
                Image(systemName: "gobackward.10")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            Button {
                vm.previousTrack()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            PlayerPlayPauseButton(progress: vm.progress, resolving: vm.playbackResolving) {
                vm.togglePlayback()
            }
            .frame(maxWidth: .infinity)

            Button {
                vm.nextTrack()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))

            Button {
                vm.skipBy(deltaMs: 30_000)
            } label: {
                Image(systemName: "goforward.30")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.86))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PressableButtonStyle(scale: 0.88))
        }
        .padding(.vertical, 4)
    }

    private var toolActionsRow: some View {
        let speedLabel = vm.playSpeed == Float(Int(vm.playSpeed))
            ? String(format: "%.1f×", vm.playSpeed)
            : String(format: "%.2g×", vm.playSpeed)

        return HStack(spacing: 0) {
            toolButton(icon: "gauge.with.needle", label: speedLabel, active: abs(vm.playSpeed - 1.0) > 0.01) {
                showSpeedSheet = true
            }
            SleepToolButton(progress: vm.progress, sleepAtTrackEnd: vm.sleepAtTrackEnd) {
                showSleepSheet = true
            }
            toolButton(icon: "scissors", label: "跳过头尾", active: vm.skipTrimEnabled) {
                showTrimSheet = true
            } onLongPress: {
                vm.setSkipTrim(enabled: !vm.skipTrimEnabled)
                vm.showToast(vm.skipTrimEnabled ? "已开启跳过头尾" : "已关闭跳过头尾")
            }
            toolButton(icon: "text.bubble", label: vm.danmakuEnabled ? "弹幕开" : "弹幕", active: vm.danmakuEnabled) {
                vm.openComments()
            } onLongPress: {
                vm.setDanmakuEnabled(!vm.danmakuEnabled)
                vm.showToast(vm.danmakuEnabled ? "已开启封面弹幕" : "已关闭封面弹幕")
            }
            toolButton(icon: "bookmark", label: "书签", active: false) {
                vm.saveCurrentBookmark()
            }
        }
    }

    private func toolButton(
        icon: String,
        label: String,
        active: Bool,
        action: @escaping () -> Void,
        onLongPress: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: active ? .semibold : .regular))
            Text(label)
                .font(.caption2.weight(active ? .semibold : .regular))
        }
        .foregroundStyle(active ? Color.white : Color.white.opacity(0.62))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(active ? Color.white.opacity(0.14) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onLongPressGesture {
            if let onLongPress { onLongPress() }
        }
    }

    private var queueFooterBar: some View {
        Button {
            showQueueSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "list.bullet")
                    .font(.subheadline.weight(.semibold))
                Text("待播列表")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !vm.queueAll.isEmpty {
                    Text("第 \(vm.currentEpisodeDisplayNumber) / \(vm.queueDisplayTotal) 集")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.70))
                }
                Image(systemName: "chevron.up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.12))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

// MARK: - Isolated Player Subviews

private struct PlayerArtworkView: View {
    let coverUrl: String?
    let size: CGFloat
    let entries: [DanmakuEntry]
    let danmakuEnabled: Bool
    @ObservedObject var progress: PlaybackProgressStore
    let onImageLoaded: (UIImage) -> Void

    var body: some View {
        ZStack {
            CoverImage(urlString: coverUrl, size: size, cornerRadius: 20, onImageLoaded: onImageLoaded)
                .overlay {
                    if danmakuEnabled && !entries.isEmpty {
                        CoverDanmakuCanvas(entries: entries, isPlaying: progress.isPlaying)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                )
                .shadow(
                    color: .black.opacity(progress.isPlaying ? 0.42 : 0.22),
                    radius: progress.isPlaying ? 24 : 10,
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
                Circle()
                    .fill(Color.white)
                    .frame(width: 68, height: 68)
                    .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
                if resolving {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: progress.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Color.black)
                        .offset(x: progress.isPlaying ? 0 : 2)
                }
            }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.90))
    }
}

private struct SleepToolButton: View {
    @ObservedObject var progress: PlaybackProgressStore
    let sleepAtTrackEnd: Bool
    let action: () -> Void

    var body: some View {
        let active = sleepAtTrackEnd || progress.sleepRemainingSeconds > 0
        let label: String = {
            if sleepAtTrackEnd { return "播完停" }
            if progress.sleepRemainingSeconds > 0 { return "\(max(1, progress.sleepRemainingSeconds / 60))分" }
            return "定时"
        }()
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 17, weight: active ? .semibold : .regular))
                Text(label)
                    .font(.caption2.weight(active ? .semibold : .regular))
            }
            .foregroundStyle(active ? Color.white : Color.white.opacity(0.62))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(active ? Color.white.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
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

// MARK: - Speed, Sleep, Trim, Effect, Comments, Queue Sheets

private struct SpeedSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    private let presets: [Float] = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
    @State private var localSpeed: Float = 1.0

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(String(format: "%.2f×", localSpeed))
                    .font(.largeTitle.monospacedDigit().bold())
                    .foregroundStyle(palette.primary)

                Slider(
                    value: $localSpeed,
                    in: 0.5...3.0,
                    step: 0.05,
                    onEditingChanged: { editing in
                        if !editing { vm.setSpeed(localSpeed) }
                    }
                )
                .tint(palette.primary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(presets, id: \.self) { val in
                        let selected = abs(localSpeed - val) < 0.02
                        Button {
                            localSpeed = val
                            vm.setSpeed(val)
                        } label: {
                            Text(String(format: "%.2g×", val))
                                .font(.subheadline.monospacedDigit().weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? palette.onPrimaryContainer : palette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(selected ? palette.primaryContainer : palette.cardHigh)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button("恢复 1.00×") {
                    localSpeed = 1.0
                    vm.setSpeed(1.0)
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.background.ignoresSafeArea())
            .onAppear { localSpeed = vm.playSpeed }
            .navigationTitle("播放倍速")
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

private struct SleepTimerSheet: View {
    @ObservedObject var vm: MainViewModel
    @ObservedObject var progress: PlaybackProgressStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var customMinutes: String = ""

    var body: some View {
        NavigationStack {
            List {
                if vm.sleepAtTrackEnd {
                    Section {
                        Text("当前：本集播完后自动暂停").foregroundStyle(palette.primary)
                    }
                } else if progress.sleepRemainingSeconds > 0 {
                    Section {
                        Text("当前剩余：\(Formatters.durationSeconds(Double(progress.sleepRemainingSeconds)))")
                            .monospacedDigit()
                            .foregroundStyle(palette.primary)
                    }
                }

                Section("快捷定时") {
                    ForEach([15, 30, 45, 60], id: \.self) { mins in
                        Button("\(mins) 分钟后暂停") {
                            vm.setSleepTimer(minutes: mins)
                            dismiss()
                        }
                    }
                    Button("本集播完后暂停") {
                        vm.setSleepAtTrackEnd()
                        dismiss()
                    }
                }

                Section("自定义分钟") {
                    HStack {
                        TextField("输入分钟数", text: $customMinutes)
                            .keyboardType(.numberPad)
                        Button("确定") {
                            if let m = Int(customMinutes), m > 0 {
                                vm.setSleepTimer(minutes: min(m, 1440))
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.primary)
                    }
                }

                if vm.sleepAtTrackEnd || progress.sleepRemainingSeconds > 0 {
                    Section {
                        Button("关闭定时", role: .destructive) {
                            vm.cancelSleepTimer()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("定时关闭")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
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

private struct QueueSheet: View {
    @ObservedObject var vm: MainViewModel
    let artworkColors: ArtworkColors
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var showTierPicker = false

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [artworkColors.secondary.opacity(0.75), Color(white: 0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollViewReader { proxy in
                    ScrollView {
                        let visible = vm.visibleQueue
                        LazyVStack(spacing: 0) {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { idx, track in
                                let isCurrent = vm.playingTrack?.id == track.id
                                let displayNum = track.officialPosition ?? track.orderNo ?? (vm.queueRangeStart + idx)
                                Button {
                                    vm.selectQueueTrack(track)
                                } label: {
                                    HStack(spacing: 12) {
                                        if isCurrent {
                                            PlayingIndicator(isPlaying: vm.progress.isPlaying, color: .white)
                                                .frame(width: 28, height: 14)
                                        } else {
                                            Text("\(displayNum)")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(Color.white.opacity(0.48))
                                                .frame(width: 28, alignment: .leading)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                                .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(0.88))
                                                .lineLimit(1)
                                            if track.duration > 0 {
                                                Text(Formatters.durationSeconds(track.duration))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(Color.white.opacity(0.50))
                                            }
                                        }
                                        Spacer()
                                        if isCurrent {
                                            Text("播放中")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(Color.white.opacity(0.85))
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Capsule().fill(Color.white.opacity(0.18)))
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .background(isCurrent ? Color.white.opacity(0.12) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(track.id)
                                .onAppear {
                                    if idx >= visible.count - 5 && vm.hasMoreQueueItems && !vm.queueLoadingMore {
                                        vm.loadMoreQueueItems(step: 50)
                                    }
                                }

                                Divider()
                                    .overlay(Color.white.opacity(0.08))
                                    .padding(.leading, 56)
                            }

                            // Bottom infinite-load footer (+50 per scroll)
                            Group {
                                if vm.queueLoadingMore {
                                    HStack(spacing: 8) {
                                        ProgressView().tint(.white)
                                        Text("正在加载后续 50 集…")
                                            .font(.caption)
                                            .foregroundStyle(Color.white.opacity(0.65))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                                } else if vm.hasMoreQueueItems {
                                    Button {
                                        vm.loadMoreQueueItems(step: 50)
                                    } label: {
                                        Text("继续加载后续 50 集")
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Color.white.opacity(0.75))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 14)
                                    }
                                    .buttonStyle(.plain)
                                    .onAppear {
                                        vm.loadMoreQueueItems(step: 50)
                                    }
                                } else if !visible.isEmpty {
                                    Text("已显示至最后一集（共 \(vm.queueDisplayTotal) 集）")
                                        .font(.caption2)
                                        .foregroundStyle(Color.white.opacity(0.42))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 16)
                                }
                            }
                        }
                        .padding(.bottom, 20)
                    }
                    .onAppear {
                        vm.prepareQueueForPresentation()
                        if let currentId = vm.playingTrack?.id {
                            DispatchQueue.main.async {
                                proxy.scrollTo(currentId, anchor: .top)
                            }
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            HStack(spacing: 10) {
                                if vm.queueAll.count > 100 {
                                    let shown = vm.visibleQueue
                                    let firstEp = shown.first?.officialPosition ?? shown.first?.orderNo ?? vm.queueRangeStart
                                    let lastEp = shown.last?.officialPosition ?? shown.last?.orderNo ?? vm.queueRangeEnd
                                    Button("\(firstEp)-\(lastEp)") {
                                        showTierPicker = true
                                    }
                                }
                                if let currentId = vm.playingTrack?.id {
                                    Button {
                                        vm.prepareQueueForPresentation()
                                        withAnimation(AppAnimation.snappy) {
                                            proxy.scrollTo(currentId, anchor: .top)
                                        }
                                    } label: {
                                        Image(systemName: "scope")
                                    }
                                }
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            HStack(spacing: 12) {
                                Button("清空", role: .destructive) {
                                    vm.stopPlayback()
                                    dismiss()
                                }
                                Button("完成") { dismiss() }
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }
            }
            .preferredColorScheme(.dark)
            .navigationTitle("待播列表（共 \(vm.queueDisplayTotal) 集）")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showTierPicker) {
                TierGridSheet(
                    title: "待播区间",
                    total: vm.queueAll.count,
                    currentStart: vm.queueRangeStart,
                    currentEnd: vm.queueRangeEnd
                ) { s, e in
                    vm.setQueueRange(start: s, end: e)
                }
                .preferredColorScheme(palette.isDark ? .dark : .light)
                .tint(palette.primary)
                .presentationDetents([.medium, .large])
            }
        }
    }
}
