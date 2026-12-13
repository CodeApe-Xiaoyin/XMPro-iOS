import SwiftUI

public struct HomeView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @State private var showChannelEditor = false
    @State private var showCategoryPicker = false
    @State private var showNovelPicker = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    private var activeChannel: HomeChannel? {
        vm.channels.first { $0.pageId == vm.selectedChannelId }
    }

    private var isRecommendChannel: Bool {
        guard let ch = activeChannel else { return false }
        return (ch.pageId == 2 || ch.title == "推荐") && !vm.allCategories.isEmpty
    }

    private var isNovelChannel: Bool {
        guard let ch = activeChannel else { return false }
        return (ch.pageId == 22 || ch.title == "小说") && !vm.novelSubcategories.isEmpty
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                topSearchAndChannels

                if vm.searchActive {
                    searchContent
                } else {
                    channelContent
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.top, 4)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await vm.loadHome()
        }
        .sheet(isPresented: $showChannelEditor) {
            ChannelEditorSheet(vm: vm)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showCategoryPicker) {
            CategoryPickerSheet(vm: vm)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showNovelPicker) {
            NovelSubcategorySheet(vm: vm)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Top Search & Channels

    private var topSearchAndChannels: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                    TextField("搜索专辑或声音", text: $vm.searchQuery)
                        .font(.subheadline)
                        .submitLabel(.search)
                        .onSubmit { vm.performSearch() }
                    if !vm.searchQuery.isEmpty || vm.searchActive {
                        Button {
                            vm.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.06)))

                Button {
                    Task {
                        if vm.searchActive {
                            vm.performSearch()
                        } else {
                            await vm.loadHome()
                        }
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.92))
            }
            .padding(.horizontal, 16)

            if vm.searchActive {
                HStack(spacing: 8) {
                    KumoneChip(title: "专辑", selected: vm.searchKind == "album") {
                        vm.performSearch(kind: "album")
                    }
                    KumoneChip(title: "声音", selected: vm.searchKind == "track") {
                        vm.performSearch(kind: "track")
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
            } else if !vm.channels.isEmpty {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.channels) { ch in
                                KumoneChip(
                                    title: ch.title,
                                    selected: vm.selectedChannelId == ch.pageId
                                ) {
                                    Task { await vm.selectChannel(pageId: ch.pageId) }
                                }
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 8)
                    }
                    .clipped()

                    Button {
                        showChannelEditor = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.92))
                    .padding(.trailing, 16)
                }

                if !vm.tabs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.tabs) { tab in
                                KumoneChip(
                                    title: tab.title,
                                    selected: vm.selectedTabId == tab.tabId,
                                    compact: true
                                ) {
                                    if isNovelChannel { vm.selectNovelSubcategory(nil) }
                                    if let cid = vm.selectedChannelId {
                                        Task { await vm.selectChannel(pageId: cid, tabId: tab.tabId) }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var searchContent: some View {
        if let err = vm.searchError {
            Text(err)
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
        }

        if vm.searchKind == "album" {
            LazyVGrid(columns: twoColumns, spacing: 18) {
                ForEach(Array(vm.searchAlbums.enumerated()), id: \.element.id) { idx, album in
                    AlbumGridTile(album: album, stats: nil) {
                        vm.openAlbum(albumId: album.id, seed: album)
                    }
                    .onAppear {
                        if idx >= vm.searchAlbums.count - 4 && vm.searchHasMore && !vm.searchLoading {
                            vm.searchMore()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        } else {
            ForEach(Array(vm.searchTracks.enumerated()), id: \.element.id) { idx, track in
                SearchTrackRow(track: track, isDownloaded: vm.hasLocalDownload(track.id)) {
                    vm.playInAlbum(track)
                } onOpenAlbum: {
                    if !track.albumKey.isEmpty {
                        let seed = try? Album(rawId: track.albumKey, title: track.album, artist: track.artist, coverUrl: track.coverUrl)
                        vm.openAlbum(albumId: track.albumKey, seed: seed)
                    }
                }
                .padding(.horizontal, 16)
                .onAppear {
                    if idx >= vm.searchTracks.count - 4 && vm.searchHasMore && !vm.searchLoading {
                        vm.searchMore()
                    }
                }
            }
        }

        if vm.searchLoading {
            HStack { Spacer(); ProgressView(); Spacer() }.padding()
        } else if vm.searchHasMore {
            Button("加载更多") { vm.searchMore() }
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .buttonStyle(.bordered)
        }
    }

    // MARK: - Channel Feeds

    @ViewBuilder
    private var channelContent: some View {
        if let err = vm.homeError {
            HStack {
                Text(err).font(.footnote).foregroundStyle(.red)
                Spacer()
                Button("重试") { Task { await vm.loadHome() } }
                    .font(.footnote.weight(.semibold))
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
            .padding(.horizontal, 16)
        }

        if vm.homeLoading && vm.sections.isEmpty && vm.categoryAlbums.isEmpty {
            homeSkeleton
        } else if isRecommendChannel {
            quickFeatureCards
            if !vm.sections.isEmpty {
                standardShelvesList
            }
            categoryDiscoveryGrid
        } else if isNovelChannel {
            novelDiscoverySection
        } else {
            standardShelvesList
        }
    }

    // MARK: - Kumone Feature Cards Shelf

    private var quickFeatureCards: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                if let playing = vm.playingTrack {
                    ContinueListeningCard(
                        track: playing,
                        progress: vm.progress,
                        fallbackGradient: [palette.primary, palette.primaryDeep]
                    ) {
                        vm.playerOpen = true
                    }
                }
                FeatureCard(
                    title: "订阅更新",
                    subtitle: vm.signedIn ? "订阅专辑与最新剧集" : "登录后同步订阅动态",
                    icon: "sparkles",
                    gradient: [Color(argb: 0xFF5C6BC0), Color(argb: 0xFF3949AB)]
                ) {
                    vm.destination = .listening
                }
                FeatureCard(
                    title: "分类发现",
                    subtitle: "按题材与热度探索好书",
                    icon: "square.grid.2x2.fill",
                    gradient: [palette.primary, palette.primaryDeep]
                ) {
                    showCategoryPicker = true
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 112)
        .compatScrollClipDisabled()
    }

    // MARK: - Category Discovery (2-Column Cover Grid)

    @ViewBuilder
    private var categoryDiscoveryGrid: some View {
        let flatCats = vm.allCategories.flatMap { $0.categories }
        let activeCat = flatCats.first { $0.id == vm.selectedCategoryId }

        HStack(alignment: .center) {
            Text("分类发现")
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            KumoneChip(title: "热门", selected: vm.categorySort == 1, compact: true) {
                vm.selectCategorySort(1)
            }
            KumoneChip(title: "最新", selected: vm.categorySort == 2, compact: true) {
                vm.selectCategorySort(2)
            }
            Button("全部") { showCategoryPicker = true }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primary)
        }
        .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(flatCats.prefix(20)) { cat in
                    KumoneChip(title: cat.name, selected: vm.selectedCategoryId == cat.id, compact: true) {
                        vm.selectCategory(cat.id)
                    }
                }
            }
            .padding(.horizontal, 16)
        }

        if let subs = activeCat?.subcategories, !subs.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    KumoneChip(title: "全部", selected: vm.selectedSubcategory == nil, compact: true) {
                        vm.selectSubcategory(nil)
                    }
                    ForEach(subs.prefix(24)) { sub in
                        KumoneChip(title: sub.name, selected: vm.selectedSubcategory == sub.name, compact: true) {
                            vm.selectSubcategory(sub.name)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }

        LazyVGrid(columns: twoColumns, spacing: 18) {
            ForEach(Array(vm.categoryAlbums.enumerated()), id: \.element.id) { idx, album in
                AlbumGridTile(album: album, stats: vm.categoryStats[album.id]) {
                    vm.openAlbum(albumId: album.id, seed: album)
                }
                .onAppear {
                    if idx >= vm.categoryAlbums.count - 4 && vm.categoryHasMore && !vm.categoryLoading {
                        vm.loadMoreCategoryAlbums()
                    }
                }
            }
        }
        .padding(.horizontal, 16)

        if vm.categoryLoading {
            HStack { Spacer(); ProgressView(); Spacer() }.padding()
        } else if vm.categoryHasMore {
            Button("加载更多") { vm.loadMoreCategoryAlbums() }
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .buttonStyle(.bordered)
        }
    }

    // MARK: - Novel Discovery

    @ViewBuilder
    private var novelDiscoverySection: some View {
        HStack {
            Text("小说题材")
                .font(.title3.weight(.bold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            if vm.novelSubcategory != nil {
                KumoneChip(title: "热门", selected: vm.novelSort == 1, compact: true) {
                    vm.selectNovelSort(1)
                }
                KumoneChip(title: "最新", selected: vm.novelSort == 2, compact: true) {
                    vm.selectNovelSort(2)
                }
            }
            Button("全部") { showNovelPicker = true }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primary)
        }
        .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                KumoneChip(title: "精选", selected: vm.novelSubcategory == nil, compact: true) {
                    vm.selectNovelSubcategory(nil)
                }
                ForEach(vm.novelSubcategories.prefix(18)) { sub in
                    KumoneChip(title: sub.name, selected: vm.novelSubcategory == sub.name, compact: true) {
                        vm.selectNovelSubcategory(sub.name)
                    }
                }
            }
            .padding(.horizontal, 16)
        }

        if vm.novelSubcategory == nil {
            standardShelvesList
        } else {
            LazyVGrid(columns: twoColumns, spacing: 18) {
                ForEach(Array(vm.novelAlbums.enumerated()), id: \.element.id) { idx, album in
                    AlbumGridTile(album: album, stats: vm.novelStats[album.id]) {
                        vm.openAlbum(albumId: album.id, seed: album)
                    }
                    .onAppear {
                        if idx >= vm.novelAlbums.count - 4 && vm.novelHasMore && !vm.novelLoading {
                            vm.loadMoreNovelAlbums()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)

            if vm.novelLoading {
                HStack { Spacer(); ProgressView(); Spacer() }.padding()
            } else if vm.novelHasMore {
                Button("加载更多") { vm.loadMoreNovelAlbums() }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Kumone Horizontal Shelves & Rankings

    @ViewBuilder
    private var standardShelvesList: some View {
        ForEach(vm.sections) { section in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(section.isRanking ? "排行榜 · \(section.title)" : section.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                    if section.isRanking {
                        Text("TOP \(section.albums.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(palette.accentGradient))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                if section.isRanking {
                    ForEach(Array(section.albums.prefix(12).enumerated()), id: \.element.id) { idx, album in
                        RankingCompactRow(album: album, stats: section.stats[album.id], rank: idx + 1) {
                            vm.openAlbum(albumId: album.id, seed: album)
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(section.albums) { album in
                                AlbumShelfTile(album: album, stats: section.stats[album.id]) {
                                    vm.openAlbum(albumId: album.id, seed: album)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .frame(height: 204)
                    .compatScrollClipDisabled()
                }
            }
        }
    }

    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                SkeletonBox(cornerRadius: 14).frame(width: 210, height: 106)
                SkeletonBox(cornerRadius: 14).frame(width: 160, height: 106)
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: twoColumns, spacing: 16) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBox(cornerRadius: 10).aspectRatio(1, contentMode: .fit)
                        SkeletonBox(cornerRadius: 4).frame(height: 14)
                        SkeletonBox(cornerRadius: 4).frame(width: 90, height: 11)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Kumone Aesthetic Subcomponents

private struct KumoneChip: View {
    let title: String
    let selected: Bool
    var compact: Bool = false
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(compact ? .caption.weight(selected ? .semibold : .medium) : .subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : palette.textPrimary)
                .padding(.horizontal, compact ? 12 : 15)
                .padding(.vertical, compact ? 6 : 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? AnyShapeStyle(palette.primary) : AnyShapeStyle(Color.primary.opacity(0.06)))
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}

private struct ContinueListeningCard: View {
    let track: Track
    @ObservedObject var progress: PlaybackProgressStore
    let fallbackGradient: [Color]
    let action: () -> Void

    @State private var colors: ArtworkColors?

    var body: some View {
        let bgColors: [Color] = {
            if let colors {
                return [colors.primary, colors.secondary]
            }
            return fallbackGradient
        }()

        Button(action: action) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    CoverImage(urlString: track.coverUrl, size: 78, cornerRadius: 11) { img in
                        if let key = track.coverUrl, !key.isEmpty {
                            let extracted = ArtworkPalette.extract(from: img, cacheKey: key)
                            if extracted != colors {
                                withAnimation(.easeInOut(duration: 0.4)) {
                                    colors = extracted
                                }
                            }
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 3)

                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.62))
                            .frame(width: 22, height: 22)
                        Image(systemName: progress.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        if progress.isPlaying {
                            PlayingIndicator(isPlaying: true, color: .white)
                                .frame(width: 11, height: 10)
                        } else {
                            Image(systemName: "headphones")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.88))
                        }
                        Text("继续收听")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Color.white.opacity(0.88))
                    }

                    Text(track.title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !track.album.isEmpty {
                        Text(track.album)
                            .font(.caption2)
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(width: 248, height: 104)
            .background(
                LinearGradient(colors: bgColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(
                        RadialGradient(
                            colors: [Color.white.opacity(0.18), Color.clear],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 140
                        )
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: (bgColors.first ?? .black).opacity(0.22), radius: 10, y: 5)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .onAppear {
            if let key = track.coverUrl, let cached = ArtworkPalette.cached(for: key) {
                colors = cached
            }
        }
        .onChange(of: track.coverUrl) { newUrl in
            if let key = newUrl, let cached = ArtworkPalette.cached(for: key) {
                colors = cached
            } else {
                colors = nil
            }
        }
    }
}

private struct FeatureCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let gradient: [Color]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(
                        RadialGradient(
                            colors: [Color.white.opacity(0.22), Color.clear],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 130
                        )
                    )

                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 28, height: 28)
                        Image(systemName: icon)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(1)
                }
                .padding(12)
            }
            .frame(width: 196, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: gradient.first?.opacity(0.18) ?? .black.opacity(0.12), radius: 10, y: 5)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

private struct AlbumShelfTile: View {
    let album: Album
    let stats: HomeAlbumStats?
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    CoverImage(urlString: album.coverUrl, size: 148, cornerRadius: 10)
                        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                    if let count = stats?.playCount, count > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill").font(.system(size: 8))
                            Text(Formatters.playCount(count)).monospacedDigit()
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.48)))
                        .padding(6)
                    }
                }

                Text(album.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(album.artist.isEmpty ? (album.total > 0 ? "共 \(album.total) 集" : "喜马拉雅") : album.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 148, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

private struct AlbumGridTile: View {
    let album: Album
    let stats: HomeAlbumStats?
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    SquareCoverImage(urlString: album.coverUrl, maxPixel: 340, cornerRadius: 10)
                        .shadow(color: .black.opacity(0.10), radius: 6, y: 3)

                    if let count = stats?.playCount, count > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill").font(.system(size: 8))
                            Text(Formatters.playCount(count)).monospacedDigit()
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.50)))
                        .padding(6)
                    }
                }

                Text(album.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 5) {
                    if stats?.finished == true {
                        Text("完结")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.primary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(palette.primary.opacity(0.12)))
                    }
                    Text(album.total > 0 ? "\(album.total) 集" : album.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

private struct RankingCompactRow: View {
    let album: Album
    let stats: HomeAlbumStats?
    let rank: Int
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.subheadline.monospacedDigit().bold())
                    .foregroundStyle(rank <= 3 ? palette.primary : palette.textSecondary)
                    .frame(width: 22)

                CoverImage(urlString: album.coverUrl, size: 58, cornerRadius: 8)

                VStack(alignment: .leading, spacing: 4) {
                    Text(album.title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        if !album.artist.isEmpty {
                            Text(album.artist)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        if let score = stats?.score {
                            Text(String(format: "%.1f 分", score))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.primary)
                        }
                        if let count = stats?.playCount, count > 0 {
                            Text(Formatters.playCount(count))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }
}

private struct SearchTrackRow: View {
    let track: Track
    let isDownloaded: Bool
    let onPlay: () -> Void
    let onOpenAlbum: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(urlString: track.coverUrl, size: 50, cornerRadius: 8)
                .onTapGesture(perform: onOpenAlbum)
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if !track.album.isEmpty {
                        Text(track.album)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                    if track.duration > 0 {
                        Text(Formatters.durationSeconds(track.duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                    if isDownloaded { DownloadBadge() }
                }
            }
            Spacer()
            Button(action: onPlay) {
                Image(systemName: "play.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.primary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(palette.primary.opacity(0.12)))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.9))
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
    }
}

// MARK: - Channel & Category Picker Sheets

private struct ChannelEditorSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                Section("可见频道") {
                    ForEach(Array(vm.channels.enumerated()), id: \.element.id) { idx, ch in
                        HStack {
                            Text("\(idx + 1). \(ch.title)")
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Button { vm.moveChannel(pageId: ch.pageId, delta: -1) } label: { Image(systemName: "arrow.up") }
                                .disabled(idx == 0).buttonStyle(.borderless)
                            Button { vm.moveChannel(pageId: ch.pageId, delta: 1) } label: { Image(systemName: "arrow.down") }
                                .disabled(idx == vm.channels.count - 1).buttonStyle(.borderless)
                            Button(role: .destructive) { vm.hideChannel(pageId: ch.pageId) } label: { Image(systemName: "xmark.circle") }
                                .disabled(vm.channels.count <= 1).buttonStyle(.borderless)
                        }
                    }
                }
                if !vm.hiddenChannels.isEmpty {
                    Section("已隐藏频道") {
                        ForEach(vm.hiddenChannels) { ch in
                            HStack {
                                Text(ch.title)
                                Spacer()
                                Button("恢复") { vm.showChannel(pageId: ch.pageId) }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .navigationTitle("频道管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("恢复默认") { vm.resetChannels() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}

private struct CategoryPickerSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    private let cols = [GridItem(.adaptive(minimum: 84), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(vm.allCategories) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.name).font(.headline)
                            LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                                ForEach(group.categories) { cat in
                                    KumoneChip(title: cat.name, selected: vm.selectedCategoryId == cat.id, compact: true) {
                                        vm.selectCategory(cat.id)
                                        dismiss()
                                    }
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("全部分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}

private struct NovelSubcategorySheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    private let cols = [GridItem(.adaptive(minimum: 84), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
                    KumoneChip(title: "精选", selected: vm.novelSubcategory == nil, compact: true) {
                        vm.selectNovelSubcategory(nil)
                        dismiss()
                    }
                    ForEach(vm.novelSubcategories) { sub in
                        KumoneChip(title: sub.name, selected: vm.novelSubcategory == sub.name, compact: true) {
                            vm.selectNovelSubcategory(sub.name)
                            dismiss()
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("全部小说题材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
            }
        }
    }
}
