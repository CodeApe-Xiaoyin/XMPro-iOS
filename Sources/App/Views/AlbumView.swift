import SwiftUI
import UIKit

@MainActor
private final class AlbumDetailLoader: ObservableObject {
    @Published var album: Album?
    @Published var tracks: [Track] = []
    @Published var total: Int = 0
    @Published var loading: Bool = false
    @Published var loadingMore: Bool = false
    @Published var error: String?
    @Published var resume: HistoryRecord?
    @Published var rangeStart: Int = 1
    @Published var rangeEnd: Int = 100

    private var loadedPages: Set<Int> = []
    private var hasLoadedOnce = false
    private var loadSeq: Int = 0

    func loadIfNeeded(albumId: String, seed: Album?, vm: MainViewModel) async {
        if let seed, album == nil {
            album = seed
            if seed.total > 0 { total = seed.total }
        }
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await reload(albumId: albumId, seed: seed, vm: vm)
    }

    func reload(albumId: String, seed: Album?, vm: MainViewModel) async {
        loadSeq += 1
        let seq = loadSeq
        loading = true
        error = nil
        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let isLoggedIn = vm.signedIn
            async let page1Req = client.album(albumId: albumId, page: 1)
            async let historyReq: [HistoryRecord] = {
                guard isLoggedIn else { return [] }
                return (try? await XmlyHistory(client: client).newest(limit: 100)) ?? []
            }()

            let page1 = try await page1Req
            guard seq == loadSeq else { return }
            let firstTrackCover = page1.tracks.first(where: { $0.coverUrl != nil })?.coverUrl
            let pageCoverLooksLikeTrackFallback = page1.album.coverUrl != nil
                && firstTrackCover != nil
                && page1.album.coverUrl == firstTrackCover
            let bestCover = (pageCoverLooksLikeTrackFallback ? (seed?.coverUrl ?? page1.album.coverUrl) : page1.album.coverUrl)
                ?? seed?.coverUrl
                ?? firstTrackCover
            let bestTitle = page1.album.title.isEmpty ? (seed?.title ?? "") : page1.album.title
            let bestArtist = page1.album.artist.isEmpty ? (seed?.artist ?? "") : page1.album.artist
            let bestArtistUid = page1.album.artistUid
                ?? seed?.artistUid
                ?? page1.tracks.first(where: { $0.artistUid != nil })?.artistUid
            let bestIntro = page1.album.intro.isEmpty ? (seed?.intro ?? "") : page1.album.intro
            let resolvedTotal = max(page1.total, page1.tracks.count)

            let resolvedAlbum = (try? Album(
                rawId: albumId,
                title: bestTitle,
                artist: bestArtist,
                artistUid: bestArtistUid,
                intro: bestIntro,
                coverUrl: bestCover,
                total: resolvedTotal
            )) ?? page1.album
            album = resolvedAlbum

            tracks = Self.enrichTracks(page1.tracks, with: resolvedAlbum)
            total = resolvedTotal
            loadedPages = [1]
            rangeStart = 1
            rangeEnd = min(100, max(1, resolvedTotal))

            let hist = await historyReq
            guard seq == loadSeq else { return }
            resume = hist.first(where: { $0.track.albumKey == albumId })
            if let local = vm.localPositions[albumId]?.max(by: { $0.at < $1.at }), local.at > (resume?.updatedAt ?? 0) {
                resume = HistoryRecord(track: local.track, positionSeconds: local.positionSeconds, updatedAt: local.at)
            }
        } catch is CancellationError {
            return
        } catch {
            guard seq == loadSeq else { return }
            self.error = error.localizedDescription
        }
        if seq == loadSeq {
            loading = false
        }
    }

    var visibleTracks: [Track] {
        guard !tracks.isEmpty else { return [] }
        let byPos = tracks.filter { t in
            if let pos = t.officialPosition {
                return pos >= rangeStart && pos <= rangeEnd
            }
            return false
        }
        if !byPos.isEmpty { return byPos }
        let s = max(0, rangeStart - 1)
        let e = min(tracks.count - 1, max(s, rangeEnd - 1))
        if s >= tracks.count { return [] }
        return Array(tracks[s...e])
    }

    func loadMoreTracks(step: Int = 50, albumId: String, vm: MainViewModel) {
        guard total > 0, rangeEnd < total, !loading, !loadingMore else { return }
        let seq = loadSeq
        let nextEnd = min(total, rangeEnd + max(1, step))
        let firstPage = (rangeEnd) / XmlyIdentifiers.albumPageSize + 1
        let lastPage = (nextEnd - 1) / XmlyIdentifiers.albumPageSize + 1
        let missing = (firstPage...lastPage).filter { !loadedPages.contains($0) }
        if missing.isEmpty {
            rangeEnd = nextEnd
            return
        }
        loadingMore = true
        Task {
            defer { self.loadingMore = false }
            do {
                let client = try vm.container.client(vm.container.activeAccount)
                var fetched: [(Int, [Track])] = []
                for p in missing {
                    let res = try await client.album(albumId: albumId, page: p)
                    guard seq == loadSeq else { return }
                    fetched.append((p, res.tracks))
                }
                guard seq == loadSeq else { return }
                var merged = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
                for (p, items) in fetched {
                    loadedPages.insert(p)
                    for t in Self.enrichTracks(items, with: album) { merged[t.id] = t }
                }
                tracks = merged.values.sorted { a, b in
                    let pa = a.officialPosition ?? a.orderNo ?? Int.max
                    let pb = b.officialPosition ?? b.orderNo ?? Int.max
                    if pa != pb { return pa < pb }
                    return a.id < b.id
                }
                rangeEnd = min(total, max(rangeEnd, nextEnd))
            } catch is CancellationError {
                return
            } catch {
                guard seq == loadSeq else { return }
                vm.showToast(error.localizedDescription)
            }
        }
    }

    func setRange(start: Int, end: Int, albumId: String, vm: MainViewModel) {
        guard total > 0 else { return }
        let clampedStart = max(1, min(start, total))
        let clampedEnd = max(clampedStart, min(end, total))
        rangeStart = clampedStart
        rangeEnd = clampedEnd

        let firstPage = (clampedStart - 1) / XmlyIdentifiers.albumPageSize + 1
        let lastPage = (clampedEnd - 1) / XmlyIdentifiers.albumPageSize + 1
        let missing = (firstPage...lastPage).filter { !loadedPages.contains($0) }
        guard !missing.isEmpty else { return }

        loadSeq += 1
        let seq = loadSeq
        Task {
            loading = true
            do {
                let client = try vm.container.client(vm.container.activeAccount)
                var fetched: [(Int, [Track])] = []
                for p in missing {
                    let res = try await client.album(albumId: albumId, page: p)
                    guard seq == loadSeq else { return }
                    fetched.append((p, res.tracks))
                }
                guard seq == loadSeq else { return }
                var merged = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
                for (p, items) in fetched {
                    loadedPages.insert(p)
                    for t in Self.enrichTracks(items, with: album) { merged[t.id] = t }
                }
                tracks = merged.values.sorted { a, b in
                    let pa = a.officialPosition ?? a.orderNo ?? Int.max
                    let pb = b.officialPosition ?? b.orderNo ?? Int.max
                    if pa != pb { return pa < pb }
                    return a.id < b.id
                }
            } catch is CancellationError {
                return
            } catch {
                guard seq == loadSeq else { return }
                vm.showToast(error.localizedDescription)
            }
            if seq == loadSeq {
                loading = false
            }
        }
    }
    private static func enrichTracks(_ list: [Track], with album: Album?) -> [Track] {
        guard let album, !album.title.isEmpty || !album.artist.isEmpty || album.coverUrl != nil else {
            return list
        }
        return list.map { t in
            guard t.album.isEmpty || t.artist.isEmpty || t.coverUrl == nil || t.artistUid == nil else {
                return t
            }
            return (try? Track(
                rawId: t.id,
                title: t.title,
                artist: t.artist.isEmpty ? album.artist : t.artist,
                artistUid: t.artistUid ?? album.artistUid,
                album: t.album.isEmpty ? album.title : t.album,
                albumId: t.albumKey.isEmpty ? album.id : t.albumKey,
                duration: t.duration,
                orderNo: t.orderNo,
                episode: t.episode,
                officialPosition: t.officialPosition,
                direction: t.direction,
                audioExt: t.audioExt,
                isPaid: t.isPaid,
                isAuthorized: t.isAuthorized,
                coverUrl: t.coverUrl ?? album.coverUrl,
                intro: t.intro
            )) ?? t
        }
    }
}

public struct AlbumView: View {
    @ObservedObject var vm: MainViewModel
    public let albumId: String
    public let seedAlbum: Album?

    @StateObject private var loader = AlbumDetailLoader()
    @Environment(\.palette) private var palette

    @State private var showFullIntro = false
    @State private var showRangePicker = false
    @State private var showBatchDownloadConfirm = false
    @State private var filterText: String = ""

    private var isSubscribed: Bool {
        vm.subscribedAlbumIds.contains(albumId)
    }

    private var displayTracks: [Track] {
        let base = loader.visibleTracks
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return base }
        return base.filter { $0.title.lowercased().contains(q) }
    }

    public init(vm: MainViewModel, albumId: String, seedAlbum: Album? = nil) {
        self.vm = vm
        self.albumId = albumId
        self.seedAlbum = seedAlbum
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let err = loader.error {
                    HStack {
                        Text(err).font(.footnote).foregroundStyle(.red)
                        Spacer()
                        Button("重试") {
                            Task { await loader.reload(albumId: albumId, seed: seedAlbum, vm: vm) }
                        }
                        .font(.footnote.weight(.semibold))
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
                }

                // Apple Podcasts Show Hero
                if let album = loader.album {
                    openHero(album)
                    actionButtons(album)
                } else if loader.loading {
                    heroSkeleton
                }

                // Episode section header + range tier pill
                HStack(spacing: 10) {
                    Text("声音")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    if loader.total > 0 {
                        Text("\(loader.total) 集")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    if loader.total > 0 {
                        Button {
                            showRangePicker = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.grid.3x3")
                                Text("\(loader.rangeStart)-\(loader.rangeEnd)")
                                    .monospacedDigit()
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(palette.primary.opacity(0.12)))
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.95))
                    }
                }
                .padding(.top, 4)

                // Lightweight inline filter for long books
                if loader.tracks.count > 10 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                        TextField("在当前区间筛选剧集", text: $filterText)
                            .font(.subheadline)
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.cardHigh))
                }

                if loader.loading && loader.tracks.isEmpty {
                    ForEach(0..<8, id: \.self) { _ in
                        HStack(spacing: 12) {
                            SkeletonBox(cornerRadius: 4).frame(width: 24, height: 14)
                            VStack(alignment: .leading, spacing: 6) {
                                SkeletonBox(cornerRadius: 4).frame(height: 15)
                                SkeletonBox(cornerRadius: 4).frame(width: 80, height: 11)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }

                ForEach(Array(displayTracks.enumerated()), id: \.element.id) { idx, track in
                    let displayNum = track.officialPosition
                        ?? track.orderNo
                        ?? (loader.rangeStart + idx)
                    let isCurrent = vm.playingTrack?.id == track.id
                    let dlTask = vm.downloadTask(for: track.id)

                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            if isCurrent {
                                AlbumTrackPlayingWave(progress: vm.progress, tint: UIColor(palette.primary))
                                    .frame(width: 26, height: 16)
                            } else {
                                Text(String(format: "%02d", displayNum))
                                    .font(.caption.monospacedDigit().weight(.medium))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(width: 26, alignment: .center)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title)
                                    .font(.callout.weight(isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? palette.primary : palette.textPrimary)
                                    .lineLimit(2)
                                HStack(spacing: 8) {
                                    if track.duration > 0 {
                                        Text(Formatters.durationSeconds(track.duration))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(palette.textSecondary)
                                    }
                                    if dlTask?.state == .done {
                                        DownloadBadge()
                                    } else if dlTask?.state == .running || dlTask?.state == .queued {
                                        Text("下载中")
                                            .font(.caption2)
                                            .foregroundStyle(palette.primary)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            Button {
                                if dlTask == nil {
                                    vm.downloadTracks([track])
                                }
                            } label: {
                                Image(systemName: dlTask?.state == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(dlTask?.state == .done ? palette.primary : palette.textSecondary.opacity(0.7))
                                    .frame(width: 32, height: 32)
                            }
                            .disabled(dlTask != nil)
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isCurrent ? palette.primary.opacity(0.08) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isCurrent {
                                vm.togglePlayback()
                            } else {
                                vm.playFromAlbumTracks(loader.tracks, albumId: albumId, total: loader.total, startingAt: track)
                            }
                        }

                        Divider()
                            .padding(.leading, 42)
                            .opacity(0.45)
                    }
                    .onAppear {
                        if filterText.isEmpty &&
                            idx >= displayTracks.count - 5 &&
                            loader.rangeEnd < loader.total &&
                            !loader.loading && !loader.loadingMore {
                            loader.loadMoreTracks(step: 50, albumId: albumId, vm: vm)
                        }
                    }
                }

                if filterText.isEmpty && loader.rangeEnd < loader.total {
                    Group {
                        if loader.loadingMore {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("正在加载后续 50 集…")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        } else {
                            Button {
                                loader.loadMoreTracks(step: 50, albumId: albumId, vm: vm)
                            } label: {
                                Text("继续加载后续 50 集（当前 \(loader.rangeStart)-\(loader.rangeEnd) / 共 \(loader.total) 集）")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.primary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(palette.primary.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                loader.loadMoreTracks(step: 50, albumId: albumId, vm: vm)
                            }
                        }
                    }
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(loader.album?.title ?? "专辑详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loader.loadIfNeeded(albumId: albumId, seed: seedAlbum, vm: vm)
        }
        .refreshable {
            await loader.reload(albumId: albumId, seed: seedAlbum, vm: vm)
        }
        .sheet(isPresented: $showRangePicker) {
            TierGridSheet(
                title: "选集区间",
                total: loader.total,
                currentStart: loader.rangeStart,
                currentEnd: loader.rangeEnd
            ) { s, e in
                loader.setRange(start: s, end: e, albumId: albumId, vm: vm)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showFullIntro) {
            NavigationStack {
                ScrollView {
                    Text(loader.album?.intro ?? "")
                        .font(.body)
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("专辑简介")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("关闭") { showFullIntro = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .alert("下载当前区间", isPresented: $showBatchDownloadConfirm) {
            Button("取消", role: .cancel) {}
            Button("开始下载") {
                let pending = loader.visibleTracks.filter { vm.downloadTask(for: $0.id) == nil }
                vm.downloadTracks(pending)
            }
        } message: {
            let pendingCount = loader.visibleTracks.filter { vm.downloadTask(for: $0.id) == nil }.count
            Text("将当前区间（\(loader.rangeStart)-\(loader.rangeEnd)）中未下载的 \(pendingCount) 集加入离线下载队列？")
        }
    }

    private func openHero(_ album: Album) -> some View {
        VStack(spacing: 14) {
            CoverImage(urlString: album.coverUrl, size: 192, cornerRadius: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(palette.isDark ? 0.36 : 0.14), radius: 16, y: 8)

            VStack(spacing: 6) {
                Text(album.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                if !album.artist.isEmpty {
                    Button {
                        vm.openAuthor(uid: album.artistUid, name: album.artist)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.circle.fill")
                                .font(.caption)
                            Text(album.artist)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .opacity(0.75)
                        }
                        .foregroundStyle(palette.primary)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))
                }

                if loader.total > 0 {
                    Text("共 \(loader.total) 集")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }

                if !album.intro.isEmpty {
                    Text(album.intro)
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                        .onTapGesture { showFullIntro = true }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var heroSkeleton: some View {
        VStack(spacing: 12) {
            SkeletonBox(cornerRadius: 16).frame(width: 192, height: 192)
            SkeletonBox(cornerRadius: 4).frame(width: 200, height: 18)
            SkeletonBox(cornerRadius: 4).frame(width: 110, height: 14)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func actionButtons(_ album: Album) -> some View {
        HStack(spacing: 12) {
            Button {
                if let resume = loader.resume {
                    vm.playInAlbum(resume.track, resumePositionMs: Int64(resume.positionSeconds * 1000))
                } else if let first = loader.tracks.first {
                    vm.playFromAlbumTracks(loader.tracks, albumId: albumId, total: loader.total, startingAt: first)
                }
            } label: {
                let label: String = {
                    if let resume = loader.resume {
                        let ep = resume.track.orderNo ?? resume.track.episode ?? XmlyIdentifiers.episodeHint(resume.track.title)
                        return ep != nil ? "继续播放 第 \(ep!) 集" : "继续播放"
                    }
                    return "播放第 1 集"
                }()
                Label(label, systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Capsule(style: .continuous).fill(palette.primary))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.97))

            Button {
                showBatchDownloadConfirm = true
            } label: {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.primary)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(palette.primaryContainer))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.92))
            .accessibilityLabel("批量下载当前区间")

            Button {
                vm.setSubscribed(albumId: album.id, subscribed: !isSubscribed)
            } label: {
                Image(systemName: isSubscribed ? "checkmark" : "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSubscribed ? .white : palette.primary)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(isSubscribed ? palette.primary : palette.primaryContainer))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.92))
            .accessibilityLabel(isSubscribed ? "取消订阅" : "订阅专辑")
        }
    }
}

private struct AlbumTrackPlayingWave: View {
    @ObservedObject var progress: PlaybackProgressStore
    let tint: UIColor

    var body: some View {
        PlayingIndicator(isPlaying: progress.isPlaying, color: tint)
    }
}
