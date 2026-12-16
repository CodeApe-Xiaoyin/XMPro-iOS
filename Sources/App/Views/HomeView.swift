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
        return ch.pageId == 2 || ch.title == "推荐"
    }

    private var isNovelChannel: Bool {
        guard let ch = activeChannel else { return false }
        return (ch.pageId == 22 || ch.title == "小说") && !vm.novelSubcategories.isEmpty
    }

    private var primaryRankingSection: HomeSection? {
        vm.sections.first(where: { $0.isRanking }) ?? vm.sections.first
    }

    private var allMergedStats: [String: HomeAlbumStats] {
        var map = vm.categoryStats
        for (k, v) in vm.homeNewBooksStats { map[k] = v }
        for (k, v) in vm.homeCrosstalkStats { map[k] = v }
        for sec in vm.sections {
            for (k, v) in sec.stats { map[k] = v }
        }
        return map
    }

    /// 顶部 3D 立体封面轮播数据（优先热播榜 + 热门有声书去重精选）
    private var heroAlbums: [Album] {
        var seen: Set<String> = []
        var list: [Album] = []
        let sources: [[Album]] = [
            primaryRankingSection?.albums ?? [],
            vm.categoryAlbums,
            vm.homeNewBooks,
        ]
        for group in sources {
            for album in group where !seen.contains(album.id) {
                seen.insert(album.id)
                list.append(album)
                if list.count >= 9 { return list }
            }
        }
        return list
    }

    /// Apple 播客 3 行分页「探索更多内容」列数据源
    private var exploreColumns: [[Album]] {
        var seen: Set<String> = []
        var pool: [Album] = []
        for album in vm.categoryAlbums + (primaryRankingSection?.albums ?? []) {
            if !seen.contains(album.id) {
                seen.insert(album.id)
                pool.append(album)
                if pool.count >= 12 { break }
            }
        }
        guard !pool.isEmpty else { return [] }
        var cols: [[Album]] = []
        var idx = 0
        while idx < pool.count {
            let end = min(pool.count, idx + 3)
            cols.append(Array(pool[idx..<end]))
            idx = end
        }
        return cols
    }

    /// 热门新书（2 行黑胶唱片书架）
    private var newBookPairs: [[Album]] {
        let source = vm.homeNewBooks.isEmpty ? Array(vm.categoryAlbums.dropFirst(4).prefix(10)) : vm.homeNewBooks
        var cols: [[Album]] = []
        var idx = 0
        while idx < source.count {
            let end = min(source.count, idx + 2)
            cols.append(Array(source[idx..<end]))
            idx = end
        }
        return cols
    }

    /// Apple 播客 2-Up 大图推荐「你可能还喜欢」
    private var youMightLikeAlbums: [Album] {
        let heroIds = Set(heroAlbums.prefix(4).map { $0.id })
        let candidates = (vm.categoryAlbums + vm.homeNewBooks).filter { !heroIds.contains($0.id) }
        return Array(candidates.prefix(10))
    }

    private struct ContinueCardItem: Identifiable {
        let id: String
        let track: Track
        let positionMs: Int64
        let durationMs: Int64
        let eyebrow: String
        let isLivePlayingTrack: Bool
    }

    private var continueItems: [ContinueCardItem] {
        var list: [ContinueCardItem] = []
        var seenAlbumKeys: Set<String> = []

        if let playing = vm.playingTrack {
            let key = playing.albumKey.isEmpty ? playing.id : playing.albumKey
            seenAlbumKeys.insert(key)
            list.append(ContinueCardItem(
                id: "live:\(playing.id)",
                track: playing,
                positionMs: vm.progress.positionMs,
                durationMs: max(vm.progress.durationMs, Int64(playing.duration * 1000)),
                eyebrow: vm.progress.isPlaying ? "正在播放" : "暂停播放",
                isLivePlayingTrack: true
            ))
        }

        let flatLocal = vm.localPositions.values
            .flatMap { $0 }
            .sorted { $0.at > $1.at }
        for pos in flatLocal {
            let key = pos.track.albumKey.isEmpty ? pos.track.id : pos.track.albumKey
            guard !seenAlbumKeys.contains(key) else { continue }
            seenAlbumKeys.insert(key)
            let dateStr = Formatters.shortDate(pos.at)
            list.append(ContinueCardItem(
                id: "local:\(pos.track.id)",
                track: pos.track,
                positionMs: Int64(pos.positionSeconds * 1000),
                durationMs: Int64(pos.track.duration * 1000),
                eyebrow: dateStr.isEmpty ? "继续收听" : dateStr,
                isLivePlayingTrack: false
            ))
            if list.count >= 6 { break }
        }

        if list.count < 6 {
            for rec in vm.history {
                let key = rec.track.albumKey.isEmpty ? rec.track.id : rec.track.albumKey
                guard !seenAlbumKeys.contains(key) else { continue }
                seenAlbumKeys.insert(key)
                let dateStr = Formatters.shortDate(rec.updatedAt)
                list.append(ContinueCardItem(
                    id: "hist:\(rec.track.id)",
                    track: rec.track,
                    positionMs: Int64(rec.positionSeconds * 1000),
                    durationMs: Int64(rec.track.duration * 1000),
                    eyebrow: dateStr.isEmpty ? "最近收听" : dateStr,
                    isLivePlayingTrack: false
                ))
                if list.count >= 6 { break }
            }
        }

        return list
    }

    private struct QuickGenreTile: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let spec: CollectionRouteSpec
        let icon: String
        let colors: [Color]
    }

    private let quickGenreTiles: [QuickGenreTile] = [
        QuickGenreTile(
            id: "g1", title: "玄幻奇幻", subtitle: "修仙与异世",
            spec: CollectionRouteSpec(title: "玄幻奇幻", subtitle: "东方玄幻与异世大作", mode: .categoryHub, categoryId: 3, subcategory: "幻想", sort: 1, themePrimaryArgb: 0xFF8C2CF8, themeSecondaryArgb: 0xFF5B14C5, themeIcon: "sparkles"),
            icon: "sparkles", colors: [Color(argb: 0xFF8C2CF8), Color(argb: 0xFF5B14C5)]
        ),
        QuickGenreTile(
            id: "g2", title: "悬疑推理", subtitle: "烧脑探案",
            spec: CollectionRouteSpec(title: "悬疑推理", subtitle: "高能烧脑与惊悚探案", mode: .categoryHub, categoryId: 3, subcategory: "悬疑", sort: 1, themePrimaryArgb: 0xFFE11D48, themeSecondaryArgb: 0xFF9F1239, themeIcon: "eye.fill"),
            icon: "eye.fill", colors: [Color(argb: 0xFFE11D48), Color(argb: 0xFF9F1239)]
        ),
        QuickGenreTile(
            id: "g3", title: "武侠仙侠", subtitle: "江湖经典",
            spec: CollectionRouteSpec(title: "武侠仙侠", subtitle: "江湖豪情与修仙经典", mode: .categoryHub, categoryId: 3, subcategory: "武侠", sort: 1, themePrimaryArgb: 0xFFFF6B35, themeSecondaryArgb: 0xFFD92D20, themeIcon: "flame.fill"),
            icon: "flame.fill", colors: [Color(argb: 0xFFFF6B35), Color(argb: 0xFFD92D20)]
        ),
        QuickGenreTile(
            id: "g4", title: "都市现代", subtitle: "逆袭职场",
            spec: CollectionRouteSpec(title: "都市现代", subtitle: "热血逆袭与职场人生", mode: .categoryHub, categoryId: 3, subcategory: "都市", sort: 1, themePrimaryArgb: 0xFF2563EB, themeSecondaryArgb: 0xFF1D4ED8, themeIcon: "building.2.fill"),
            icon: "building.2.fill", colors: [Color(argb: 0xFF2563EB), Color(argb: 0xFF1D4ED8)]
        ),
        QuickGenreTile(
            id: "g5", title: "相声评书", subtitle: "茶馆笑谈",
            spec: CollectionRouteSpec(title: "相声评书", subtitle: "精选茶馆名家与口碑合集", mode: .categoryHub, categoryId: 12, subcategory: nil, sort: 1, themePrimaryArgb: 0xFFF59E0B, themeSecondaryArgb: 0xFFC96A04, themeIcon: "theatermasks.fill"),
            icon: "theatermasks.fill", colors: [Color(argb: 0xFFF59E0B), Color(argb: 0xFFC96A04)]
        ),
        QuickGenreTile(
            id: "g6", title: "历史人文", subtitle: "纵览古今",
            spec: CollectionRouteSpec(title: "历史人文", subtitle: "品读历史与文化经典", mode: .categoryHub, categoryId: 9, subcategory: nil, sort: 1, themePrimaryArgb: 0xFF5856D6, themeSecondaryArgb: 0xFF342EA3, themeIcon: "building.columns.fill"),
            icon: "building.columns.fill", colors: [Color(argb: 0xFF5856D6), Color(argb: 0xFF342EA3)]
        ),
        QuickGenreTile(
            id: "g7", title: "商业财经", subtitle: "财商投资",
            spec: CollectionRouteSpec(title: "商业财经", subtitle: "商界财经与投资洞察", mode: .categoryHub, categoryId: 8, subcategory: nil, sort: 1, themePrimaryArgb: 0xFF00B82B, themeSecondaryArgb: 0xFF008F1F, themeIcon: "chart.bar.fill"),
            icon: "chart.bar.fill", colors: [Color(argb: 0xFF00B82B), Color(argb: 0xFF008F1F)]
        ),
        QuickGenreTile(
            id: "g8", title: "助眠音乐", subtitle: "舒缓放松",
            spec: CollectionRouteSpec(title: "助眠音乐", subtitle: "轻音乐与冥想疗愈", mode: .categoryHub, categoryId: 2, subcategory: "轻音乐", sort: 1, themePrimaryArgb: 0xFF0EA5E9, themeSecondaryArgb: 0xFF0369A1, themeIcon: "moon.stars.fill"),
            icon: "moon.stars.fill", colors: [Color(argb: 0xFF0EA5E9), Color(argb: 0xFF0369A1)]
        ),
    ]

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                headerAndChannels

                if let err = vm.homeError {
                    HStack {
                        Text(err).font(.footnote).foregroundStyle(.red)
                        Spacer()
                        Button("重试") { Task { await vm.loadHome() } }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(palette.primary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
                    .padding(.horizontal, 16)
                }

                if vm.homeLoading && vm.sections.isEmpty && vm.categoryAlbums.isEmpty {
                    homeSkeleton
                } else if isRecommendChannel {
                    editorialRecommendStorefront
                } else if isNovelChannel {
                    novelDiscoverySection
                } else {
                    standardShelvesList
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.top, 8)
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

    // MARK: - Top Apple Podcasts Header & Channel Switcher

    private var headerAndChannels: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("主页")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                PodcastsAccountAvatarButton(vm: vm)
            }
            .padding(.horizontal, 16)

            if !vm.channels.isEmpty {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.channels) { ch in
                                PodcastsFilterChip(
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
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(palette.cardHigh))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.92))
                    .padding(.trailing, 16)
                    .accessibilityLabel("频道管理")
                }

                if !vm.tabs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(vm.tabs) { tab in
                                PodcastsFilterChip(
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

    // MARK: - Hybrid Editorial Storefront + Apple Podcasts Recommend Home

    @ViewBuilder
    private var editorialRecommendStorefront: some View {
        // 1. 3D CoverFlow 立体封面焦点轮播（图 1 & 图 2 标志性顶部书墙）
        if !heroAlbums.isEmpty {
            CoverFlowHeroCarousel(
                albums: heroAlbums,
                stats: allMergedStats,
                onSelect: { album in
                    vm.openAlbum(albumId: album.id, seed: album)
                }
            )
        }

        // 2. 继续播放 ›（Apple 播客紫色进度胶囊）
        if !continueItems.isEmpty {
            continuePlayingShelf
        }

        // 3. 探索更多内容 ›（图 4 Apple 播客 3 行横向分页精选列）
        if !exploreColumns.isEmpty {
            appleExploreThreeRowSection
        }

        // 4. 热门新书 ›（图 1 & 图 2 黑胶唱片感 2 行横向书架）
        if !newBookPairs.isEmpty {
            vinylNewBooksShelf
        }

        // 5. 热门榜单 ›（图 1 & 图 2 柔和粉彩三封榜单合集卡片）
        if !heroAlbums.isEmpty {
            pastelChartsSection
        }

        // 6. 你可能还喜欢 ›（图 3 & 图 4 Apple 播客双联大方形封面轮播）
        if !youMightLikeAlbums.isEmpty {
            appleLargeArtworkSection(
                title: "你可能还喜欢",
                subtitle: "基于热度与口碑精选",
                albums: youMightLikeAlbums
            ) {
                vm.openCollection(.youMightLike)
            }
        }

        // 7. 多题材竖版书城货架（图 1 & 图 2：玄幻奇幻 / 悬疑推理 / 都市现代 / 历史人文 / 言情古风）
        ForEach(vm.homeGenreShelves) { shelf in
            genreBookShelfSection(shelf)
        }

        // 8. 相声评书 · 轻松一刻（图 1 & 图 2 底部评书专题大卡）
        if vm.homeCrosstalkAlbums.count >= 3 {
            editorialShowcaseSection
        }

        // 9. 探索分类 ›（图 1 & 图 2 双行图标分类胶囊）
        compactCategoriesSection

        // 10. 完整交互式分类发现（底部保留全部 50+ 分类无限流探索）
        if !vm.allCategories.isEmpty {
            categoryDiscoveryGrid
        }
    }

    // MARK: - Section 2: Continue Playing

    private var continuePlayingShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "继续播放", subtitle: nil) {
                vm.destination = .listening
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(continueItems) { item in
                        PodcastsContinueCard(
                            track: item.track,
                            eyebrow: item.eyebrow,
                            staticPositionMs: item.positionMs,
                            staticDurationMs: item.durationMs,
                            isLivePlayingTrack: item.isLivePlayingTrack,
                            progress: vm.progress,
                            onPlayTap: {
                                if item.isLivePlayingTrack {
                                    vm.togglePlayback()
                                } else {
                                    vm.playInAlbum(item.track, resumePositionMs: item.positionMs)
                                }
                            },
                            onCardTap: {
                                if item.isLivePlayingTrack {
                                    vm.playerOpen = true
                                } else if !item.track.albumKey.isEmpty {
                                    let seed = try? Album(
                                        rawId: item.track.albumKey,
                                        title: item.track.album,
                                        artist: item.track.artist,
                                        artistUid: item.track.artistUid,
                                        coverUrl: item.track.coverUrl
                                    )
                                    vm.openAlbum(albumId: item.track.albumKey, seed: seed)
                                } else {
                                    vm.playInAlbum(item.track, resumePositionMs: item.positionMs)
                                }
                            },
                            onOpenAlbum: {
                                if !item.track.albumKey.isEmpty {
                                    let seed = try? Album(
                                        rawId: item.track.albumKey,
                                        title: item.track.album,
                                        artist: item.track.artist,
                                        artistUid: item.track.artistUid,
                                        coverUrl: item.track.coverUrl
                                    )
                                    vm.openAlbum(albumId: item.track.albumKey, seed: seed)
                                }
                            },
                            onBookmark: {
                                if item.isLivePlayingTrack {
                                    vm.saveCurrentBookmark()
                                } else {
                                    vm.playInAlbum(item.track, resumePositionMs: item.positionMs)
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 3: Apple Podcasts 3-Row Paged Editorial Columns (Image 4 Top + Image 1/2)

    private var appleExploreThreeRowSection: some View {
        let statsMap = allMergedStats
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "探索更多内容", subtitle: "基于热度为你精选") {
                vm.openCollection(.exploreMore)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(exploreColumns.enumerated()), id: \.offset) { _, col in
                        VStack(spacing: 0) {
                            ForEach(Array(col.enumerated()), id: \.element.id) { rowIdx, album in
                                AppleEditorialListRow(
                                    album: album,
                                    stats: statsMap[album.id],
                                    isSubscribed: vm.subscribedAlbumIds.contains(album.id),
                                    onTap: {
                                        vm.openAlbum(albumId: album.id, seed: album)
                                    },
                                    onToggleSubscribe: {
                                        vm.setSubscribed(albumId: album.id, subscribed: !vm.subscribedAlbumIds.contains(album.id))
                                    },
                                    onOpenAuthor: album.artist.isEmpty ? nil : {
                                        vm.openAuthor(uid: album.artistUid, name: album.artist)
                                    }
                                )
                                if rowIdx < col.count - 1 {
                                    Divider()
                                        .padding(.leading, 82)
                                        .opacity(0.55)
                                }
                            }
                        }
                        .frame(width: 318)
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 4: Vinyl / Disc Peek 2-Row Shelf ("热门新书", Image 1 & 2 Signature!)

    private var vinylNewBooksShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "热门新书", subtitle: "近期高热上架好书") {
                vm.openCollection(.newBooks)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(Array(newBookPairs.enumerated()), id: \.offset) { colIdx, pair in
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(Array(pair.enumerated()), id: \.element.id) { rowIdx, album in
                                let tintIndex = (colIdx * 2 + rowIdx) % 4
                                VinylBookTile(
                                    album: album,
                                    accentColor: vinylAccentColor(for: tintIndex),
                                    onTap: {
                                        vm.openAlbum(albumId: album.id, seed: album)
                                    }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    private func vinylAccentColor(for index: Int) -> Color {
        switch index {
        case 0: return palette.primary
        case 1: return Color(argb: 0xFF3B82F6)
        case 2: return Color(argb: 0xFFE11D48)
        default: return Color(argb: 0xFFF59E0B)
        }
    }

    // MARK: - Section 5: Pastel Editorial 3-Cover Chart Cards ("热门榜单", Image 1 & 2)

    private var pastelChartsSection: some View {
        let statsMap = allMergedStats
        let hotAlbums = Array((primaryRankingSection?.albums ?? vm.categoryAlbums).prefix(3))
        let risingAlbums = Array((vm.homeNewBooks.isEmpty ? Array(vm.categoryAlbums.dropFirst(3)) : vm.homeNewBooks).prefix(3))
        let topScoredAlbums = Array(
            vm.categoryAlbums
                .sorted { (statsMap[$0.id]?.score ?? 0) > (statsMap[$1.id]?.score ?? 0) }
                .prefix(3)
        )

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "热门榜单", subtitle: "喜马拉雅实时风向标") {
                vm.openCollection(.hotChart)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    if !hotAlbums.isEmpty {
                        PastelChartCard(
                            title: "热播总榜",
                            tintLight: Color(argb: 0xFFF4EEFF),
                            tintDark: Color(argb: 0xFF211833),
                            accent: palette.primary,
                            albums: hotAlbums,
                            stats: statsMap,
                            onOpenChart: { vm.openCollection(.hotChart) },
                            onSelectAlbum: { vm.openAlbum(albumId: $0.id, seed: $0) }
                        )
                    }
                    if !risingAlbums.isEmpty {
                        PastelChartCard(
                            title: "新书飙升榜",
                            tintLight: Color(argb: 0xFFEEF5FF),
                            tintDark: Color(argb: 0xFF152033),
                            accent: Color(argb: 0xFF3B82F6),
                            albums: risingAlbums,
                            stats: statsMap,
                            onOpenChart: { vm.openCollection(.risingChart) },
                            onSelectAlbum: { vm.openAlbum(albumId: $0.id, seed: $0) }
                        )
                    }
                    if !topScoredAlbums.isEmpty {
                        PastelChartCard(
                            title: "高分口碑榜",
                            tintLight: Color(argb: 0xFFFDF0F6),
                            tintDark: Color(argb: 0xFF2B1824),
                            accent: Color(argb: 0xFFE11D48),
                            albums: topScoredAlbums,
                            stats: statsMap,
                            onOpenChart: { vm.openCollection(.highScoreChart) },
                            onSelectAlbum: { vm.openAlbum(albumId: $0.id, seed: $0) }
                        )
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 6: Apple Podcasts Large 2-Up Square Artwork Carousel (Image 3 & 4!)

    private func appleLargeArtworkSection(
        title: String,
        subtitle: String?,
        albums: [Album],
        onHeaderTap: @escaping () -> Void
    ) -> some View {
        let statsMap = allMergedStats
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: title, subtitle: subtitle, action: onHeaderTap)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        AppleLargeArtworkTile(album: album, stats: statsMap[album.id]) {
                            vm.openAlbum(albumId: album.id, seed: album)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 7: Multi-Genre Vertical Bookshelf Rows (Image 1 & 2)

    private func genreBookShelfSection(_ shelf: HomeEditorialShelf) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: shelf.title, subtitle: shelf.subtitle) {
                vm.openCollection(CollectionRouteSpec(
                    title: shelf.title,
                    subtitle: shelf.subtitle,
                    mode: .categoryHub,
                    categoryId: shelf.categoryId,
                    subcategory: shelf.subcategory,
                    sort: shelf.sort
                ))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(shelf.albums) { album in
                        PortraitBookCard(album: album, stats: shelf.stats[album.id]) {
                            vm.openAlbum(albumId: album.id, seed: album)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 8: Editorial Showcase Cards ("相声评书 · 轻松一刻", Image 1 & 2 Bottom)

    private var editorialShowcaseSection: some View {
        let all = vm.homeCrosstalkAlbums
        let chunks: [[Album]] = {
            var res: [[Album]] = []
            var idx = 0
            while idx < all.count {
                let end = min(all.count, idx + 4)
                let slice = Array(all[idx..<end])
                if !slice.isEmpty { res.append(slice) }
                idx = end
                if res.count >= 3 { break }
            }
            return res
        }()

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "相声评书", subtitle: "精选茶馆名家与口碑合集") {
                vm.openCollection(CollectionRouteSpec(
                    title: "相声评书",
                    subtitle: "精选茶馆名家与口碑合集",
                    mode: .categoryHub,
                    categoryId: 12,
                    subcategory: nil,
                    sort: 1,
                    themePrimaryArgb: 0xFFF59E0B,
                    themeSecondaryArgb: 0xFFC96A04,
                    themeIcon: "theatermasks.fill"
                ))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(chunks.enumerated()), id: \.offset) { idx, group in
                        if let lead = group.first {
                            EditorialShowcaseCard(
                                lead: lead,
                                companions: Array(group.dropFirst().prefix(3)),
                                badge: idx == 0 ? "名家精选" : (idx == 1 ? "爆笑解压" : "助眠必听"),
                                onSelect: { album in
                                    vm.openAlbum(albumId: album.id, seed: album)
                                }
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 9: Compact 2-Row Stacked Category Pills ("探索分类", Image 1 & 2)

    private var compactCategoriesSection: some View {
        let pairs: [[QuickGenreTile]] = {
            var cols: [[QuickGenreTile]] = []
            var idx = 0
            while idx < quickGenreTiles.count {
                let end = min(quickGenreTiles.count, idx + 2)
                cols.append(Array(quickGenreTiles[idx..<end]))
                idx = end
            }
            return cols
        }()

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "探索分类", subtitle: "快速直达喜爱的题材") {
                vm.destination = .search
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                        VStack(spacing: 10) {
                            ForEach(pair) { tile in
                                Button {
                                    vm.openCollection(tile.spec)
                                } label: {
                                    HStack(spacing: 11) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(LinearGradient(colors: tile.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                                .frame(width: 42, height: 42)
                                            Image(systemName: tile.icon)
                                                .font(.system(size: 17, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tile.title)
                                                .font(.system(size: 14.5, weight: .semibold))
                                                .foregroundStyle(palette.textPrimary)
                                            Text(tile.subtitle)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .frame(width: 162)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(palette.isDark ? palette.card : palette.cardHigh.opacity(0.68))
                                    )
                                }
                                .buttonStyle(PressableButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Section 10: Interactive Full Category Discovery Grid

    @ViewBuilder
    private var categoryDiscoveryGrid: some View {
        let flatCats = vm.allCategories.flatMap { $0.categories }
        let activeCat = flatCats.first { $0.id == vm.selectedCategoryId }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Button {
                    showCategoryPicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text("全部有声书库")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textSecondary.opacity(0.65))
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                PodcastsFilterChip(title: "热门", selected: vm.categorySort == 1, compact: true) {
                    vm.selectCategorySort(1)
                }
                PodcastsFilterChip(title: "最新", selected: vm.categorySort == 2, compact: true) {
                    vm.selectCategorySort(2)
                }
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(flatCats.prefix(20)) { cat in
                        PodcastsFilterChip(title: cat.name, selected: vm.selectedCategoryId == cat.id, compact: true) {
                            vm.selectCategory(cat.id)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            if let subs = activeCat?.subcategories, !subs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PodcastsFilterChip(title: "全部", selected: vm.selectedSubcategory == nil, compact: true) {
                            vm.selectSubcategory(nil)
                        }
                        ForEach(subs.prefix(24)) { sub in
                            PodcastsFilterChip(title: sub.name, selected: vm.selectedSubcategory == sub.name, compact: true) {
                                vm.selectSubcategory(sub.name)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            LazyVGrid(columns: twoColumns, spacing: 20) {
                ForEach(Array(vm.categoryAlbums.enumerated()), id: \.element.id) { idx, album in
                    PodcastsAlbumGridTile(album: album, stats: vm.categoryStats[album.id]) {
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
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                    .padding(.horizontal, 16)
                    .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Novel Discovery & Standard Non-Recommend Channels

    @ViewBuilder
    private var novelDiscoverySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    showNovelPicker = true
                } label: {
                    HStack(spacing: 4) {
                        Text("小说题材")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textSecondary.opacity(0.65))
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                if vm.novelSubcategory != nil {
                    PodcastsFilterChip(title: "热门", selected: vm.novelSort == 1, compact: true) {
                        vm.selectNovelSort(1)
                    }
                    PodcastsFilterChip(title: "最新", selected: vm.novelSort == 2, compact: true) {
                        vm.selectNovelSort(2)
                    }
                }
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    PodcastsFilterChip(title: "精选", selected: vm.novelSubcategory == nil, compact: true) {
                        vm.selectNovelSubcategory(nil)
                    }
                    ForEach(vm.novelSubcategories.prefix(18)) { sub in
                        PodcastsFilterChip(title: sub.name, selected: vm.novelSubcategory == sub.name, compact: true) {
                            vm.selectNovelSubcategory(sub.name)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }

            if vm.novelSubcategory == nil {
                standardShelvesList
            } else {
                LazyVGrid(columns: twoColumns, spacing: 20) {
                    ForEach(Array(vm.novelAlbums.enumerated()), id: \.element.id) { idx, album in
                        PodcastsAlbumGridTile(album: album, stats: vm.novelStats[album.id]) {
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
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                        .padding(.horizontal, 16)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var standardShelvesList: some View {
        ForEach(vm.sections) { section in
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(
                    title: section.isRanking ? "排行榜 · \(section.title)" : section.title,
                    subtitle: nil,
                    action: nil
                )

                if section.isRanking {
                    VStack(spacing: 0) {
                        ForEach(Array(section.albums.prefix(12).enumerated()), id: \.element.id) { idx, album in
                            PodcastsRankingRow(album: album, stats: section.stats[album.id], rank: idx + 1) {
                                vm.openAlbum(albumId: album.id, seed: album)
                            }
                            .padding(.horizontal, 16)

                            if idx < min(section.albums.count, 12) - 1 {
                                Divider()
                                    .padding(.leading, 108)
                                    .padding(.trailing, 16)
                                    .opacity(0.55)
                            }
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(section.albums) { album in
                                AppleLargeArtworkTile(album: album, stats: section.stats[album.id]) {
                                    vm.openAlbum(albumId: album.id, seed: album)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .compatScrollClipDisabled()
                }
            }
        }
    }

    // MARK: - Reusable Apple Podcasts Section Header

    private func sectionHeader(title: String, subtitle: String?, action: (() -> Void)?) -> some View {
        let label = VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                if action != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(palette.textSecondary.opacity(0.60))
                }
                Spacer()
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.horizontal, 16)
        .contentShape(Rectangle())

        return Group {
            if let action {
                Button(action: action) { label }.buttonStyle(.plain)
            } else {
                label
            }
        }
    }

    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Spacer()
                SkeletonBox(cornerRadius: 16).frame(width: 210, height: 210)
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonBox(cornerRadius: 12).frame(width: 170, height: 170)
                            SkeletonBox(cornerRadius: 4).frame(width: 140, height: 14)
                            SkeletonBox(cornerRadius: 4).frame(width: 90, height: 11)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - 1. 3D CoverFlow Hero Carousel (Image 1 & Image 2 Top Showcase)

private struct CoverFlowHeroCarousel: View {
    let albums: [Album]
    let stats: [String: HomeAlbumStats]
    let onSelect: (Album) -> Void

    @Environment(\.palette) private var palette

    private let cardWidth: CGFloat = 212

    var body: some View {
        GeometryReader { outer in
            let sideInset = max(16, (outer.size.width - cardWidth) / 2)
            let viewportMidX = outer.frame(in: .global).midX

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(albums) { album in
                        GeometryReader { geo in
                            let cardMidX = geo.frame(in: .global).midX
                            let delta = (cardMidX - viewportMidX) / max(1, cardWidth)
                            let clamped = max(-1.5, min(1.5, delta))
                            let absDelta = abs(clamped)
                            let scale = max(0.82, 1.0 - absDelta * 0.16)
                            let angle = -clamped * 24.0
                            let opacity = max(0.76, 1.0 - absDelta * 0.22)
                            let isCenter = absDelta < 0.45

                            Button {
                                onSelect(album)
                            } label: {
                                VStack(spacing: 10) {
                                    ZStack(alignment: .bottomLeading) {
                                        CoverImage(urlString: album.coverUrl, size: cardWidth, cornerRadius: 16)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
                                            )
                                            .shadow(
                                                color: .black.opacity(isCenter ? (palette.isDark ? 0.50 : 0.24) : 0.12),
                                                radius: isCenter ? 18 : 8,
                                                y: isCenter ? 10 : 4
                                            )

                                        if let score = stats[album.id]?.score {
                                            Text(String(format: "%.1f 分", score))
                                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3.5)
                                                .background(Capsule().fill(Color.black.opacity(0.55)))
                                                .padding(10)
                                                .opacity(isCenter ? 1 : 0)
                                        }
                                    }

                                    VStack(spacing: 2) {
                                        Text(album.title)
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        let sub: String = {
                                            var parts: [String] = []
                                            if !album.artist.isEmpty { parts.append(album.artist) }
                                            if let count = stats[album.id]?.playCount, count > 0 {
                                                parts.append("\(Formatters.playCount(count))播放")
                                            }
                                            return parts.isEmpty ? "编辑精选推荐" : parts.joined(separator: " · ")
                                        }()
                                        Text(sub)
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(width: cardWidth)
                                    .opacity(isCenter ? 1 : 0.0)
                                    .animation(.easeOut(duration: 0.18), value: isCenter)
                                }
                                .scaleEffect(scale)
                                .rotation3DEffect(
                                    .degrees(angle),
                                    axis: (x: 0, y: 1, z: 0),
                                    perspective: 0.52
                                )
                                .opacity(opacity)
                            }
                            .buttonStyle(.plain)
                            .frame(width: cardWidth, height: 266)
                        }
                        .frame(width: cardWidth, height: 266)
                        .id(album.id)
                    }
                }
                .padding(.horizontal, sideInset)
                .compatScrollTargetLayout()
            }
            .compatScrollTargetBehaviorViewAligned()
            .compatScrollClipDisabled()
        }
        .frame(height: 274)
    }
}

// MARK: - 2. Apple Podcasts 3-Row Editorial List Row (Image 4 Top)

private struct AppleEditorialListRow: View {
    let album: Album
    let stats: HomeAlbumStats?
    let isSubscribed: Bool
    let onTap: () -> Void
    let onToggleSubscribe: () -> Void
    let onOpenAuthor: (() -> Void)?

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            CoverImage(urlString: album.coverUrl, size: 70, cornerRadius: 11)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(palette.isDark ? 0.24 : 0.06), radius: 5, y: 2)

            VStack(alignment: .leading, spacing: 4) {
                let eyebrow: String = {
                    var parts: [String] = []
                    if let score = stats?.score { parts.append(String(format: "%.1f分", score)) }
                    if !album.artist.isEmpty { parts.append(album.artist) }
                    if parts.isEmpty { parts.append("编辑推荐") }
                    return parts.joined(separator: " · ")
                }()
                Text(eyebrow)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)

                Text(album.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 8) {
                    Button(action: onTap) {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            let badge: String = {
                                if let c = stats?.playCount, c > 0 { return Formatters.playCount(c) }
                                if album.total > 0 { return "\(album.total) 集" }
                                return "立即收听"
                            }()
                            Text(badge)
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        }
                        .foregroundStyle(palette.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule(style: .continuous).fill(palette.primaryContainer))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.94))

                    Spacer()

                    Menu {
                        Button(action: onTap) {
                            Label("查看专辑详情", systemImage: "rectangle.stack")
                        }
                        Button(action: onToggleSubscribe) {
                            Label(isSubscribed ? "取消订阅" : "订阅专辑", systemImage: isSubscribed ? "checkmark.circle.fill" : "plus.circle")
                        }
                        if let onOpenAuthor {
                            Button(action: onOpenAuthor) {
                                Label("查看主播作品", systemImage: "person.circle")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.textSecondary.opacity(0.75))
                            .frame(width: 28, height: 24)
                    }
                }
                .padding(.top, 1)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

// MARK: - 3. Vinyl / Disc Peek New Book Tile (Image 1 & 2 Iconic Vinyl Shelf!)

private struct VinylBookTile: View {
    let album: Album
    let accentColor: Color
    let onTap: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .leading) {
                    // Sleek vinyl disc peeking out on the right side
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        Color(white: palette.isDark ? 0.24 : 0.18),
                                        Color(white: palette.isDark ? 0.12 : 0.08),
                                        Color(white: palette.isDark ? 0.20 : 0.14),
                                        Color.black,
                                    ],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: 44
                                )
                            )
                            .frame(width: 82, height: 82)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                            )

                        Circle()
                            .fill(accentColor)
                            .frame(width: 24, height: 24)

                        Circle()
                            .fill(palette.background)
                            .frame(width: 6, height: 6)
                    }
                    .offset(x: 26)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 2)

                    CoverImage(urlString: album.coverUrl, size: 94, cornerRadius: 10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(palette.isDark ? 0.34 : 0.14), radius: 7, y: 3)
                }
                .frame(width: 112, height: 96, alignment: .leading)

                Text(album.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(album.artist.isEmpty ? "热门新书" : album.artist)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 112, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
    }
}

// MARK: - 4. Pastel Editorial 3-Cover Chart Card (Image 1 & 2 "热门榜单")

private struct PastelChartCard: View {
    let title: String
    let tintLight: Color
    let tintDark: Color
    let accent: Color
    let albums: [Album]
    let stats: [String: HomeAlbumStats]
    let onOpenChart: () -> Void
    let onSelectAlbum: (Album) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 14) {
            Button(action: onOpenChart) {
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(accent.opacity(0.65))
                        Text(title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(accent.opacity(0.65))
                    }

                    // 3-Cover Overlapping Triptych Fan
                    ZStack {
                        if albums.count >= 2 {
                            CoverImage(urlString: albums[1].coverUrl, size: 62, cornerRadius: 10)
                                .rotationEffect(.degrees(-7))
                                .offset(x: -56, y: 6)
                                .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                        }
                        if albums.count >= 3 {
                            CoverImage(urlString: albums[2].coverUrl, size: 62, cornerRadius: 10)
                                .rotationEffect(.degrees(7))
                                .offset(x: 56, y: 6)
                                .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                        }
                        if let first = albums.first {
                            CoverImage(urlString: first.coverUrl, size: 78, cornerRadius: 12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                                )
                                .shadow(color: accent.opacity(0.24), radius: 10, y: 5)
                        }
                    }
                    .frame(height: 86)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Top 3 Numbered Rows
            VStack(spacing: 8) {
                ForEach(Array(albums.prefix(3).enumerated()), id: \.element.id) { idx, album in
                    Button {
                        onSelectAlbum(album)
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(idx + 1)")
                                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(idx == 0 ? accent : palette.textSecondary)
                                .frame(width: 16)

                            Text(album.title)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if let score = stats[album.id]?.score {
                                Text(String(format: "%.1f", score))
                                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().opacity(0.35)

            Button(action: onOpenChart) {
                HStack(spacing: 4) {
                    Text("查看完整榜单")
                        .font(.system(size: 12.5, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width: 284)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.isDark ? tintDark : tintLight)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(accent.opacity(palette.isDark ? 0.22 : 0.10), lineWidth: 0.6)
        )
    }
}

// MARK: - 5. Apple Podcasts Large 2-Up Artwork Tile (Image 3 & 4!)

private struct AppleLargeArtworkTile: View {
    let album: Album
    let stats: HomeAlbumStats?
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 7) {
                CoverImage(urlString: album.coverUrl, size: 172, cornerRadius: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.08), radius: 8, y: 3)

                Text(album.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    let meta: String = {
                        if stats?.finished == true { return "已完结" }
                        if !album.artist.isEmpty { return album.artist }
                        if album.total > 0 { return "共 \(album.total) 集" }
                        return "精选节目"
                    }()
                    Text(meta)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if let score = stats?.score {
                        Text(String(format: "%.1f分", score))
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.primary)
                    }
                }
            }
            .frame(width: 172, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

// MARK: - 6. Portrait Bookshelf Card (Image 1 & 2 Multi-Genre Shelves)

private struct PortraitBookCard: View {
    let album: Album
    let stats: HomeAlbumStats?
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .leading) {
                    CoverImage(urlString: album.coverUrl, size: 138, cornerRadius: 10)
                        .frame(width: 108, height: 138)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        // Subtle book-spine sheen along the left edge
                        .overlay(alignment: .leading) {
                            LinearGradient(
                                colors: [Color.white.opacity(0.28), Color.black.opacity(0.14), Color.clear],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 8)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(palette.isDark ? 0.34 : 0.14), radius: 7, y: 4)
                }

                Text(album.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                let sub = album.artist.isEmpty
                    ? (stats?.playCount.map { Formatters.playCount($0) } ?? "有声书")
                    : album.artist
                Text(sub)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 108, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
    }
}

// MARK: - 7. Editorial Showcase Card ("相声评书", Image 1 & 2 Bottom Feature Card)

private struct EditorialShowcaseCard: View {
    let lead: Album
    let companions: [Album]
    let badge: String
    let onSelect: (Album) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            Button {
                onSelect(lead)
            } label: {
                ZStack(alignment: .bottomLeading) {
                    CoverImage(urlString: lead.coverUrl, size: 300, cornerRadius: 0)
                        .frame(width: 300, height: 132, alignment: .top)
                        .clipped()

                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.76)],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(badge)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(palette.primary))

                        Text(lead.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        if !lead.artist.isEmpty {
                            Text(lead.artist)
                                .font(.system(size: 12))
                                .foregroundStyle(Color.white.opacity(0.80))
                                .lineLimit(1)
                        }
                    }
                    .padding(14)
                }
                .frame(width: 300, height: 132)
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                ForEach(companions) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            CoverImage(urlString: item.coverUrl, size: 84, cornerRadius: 9)
                            Text(item.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(width: 84, alignment: .leading)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))
                }
            }
            .padding(12)
            .frame(width: 300, alignment: .leading)
            .background(palette.isDark ? palette.card : palette.cardHigh.opacity(0.55))
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(palette.outline.opacity(0.45), lineWidth: 0.5)
        )
    }
}

// MARK: - Shared Home Subcomponents

private struct PodcastsFilterChip: View {
    let title: String
    let selected: Bool
    var compact: Bool = false
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(compact ? .caption.weight(selected ? .semibold : .medium) : .subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? .white : palette.textPrimary)
                .padding(.horizontal, compact ? 12 : 15)
                .padding(.vertical, compact ? 6.5 : 7.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? palette.primary : palette.cardHigh)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }
}

private struct PodcastsContinueCard: View {
    let track: Track
    let eyebrow: String
    let staticPositionMs: Int64
    let staticDurationMs: Int64
    let isLivePlayingTrack: Bool
    @ObservedObject var progress: PlaybackProgressStore
    let onPlayTap: () -> Void
    let onCardTap: () -> Void
    let onOpenAlbum: () -> Void
    let onBookmark: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        let curPos = isLivePlayingTrack ? progress.positionMs : staticPositionMs
        let curDur = isLivePlayingTrack ? max(progress.durationMs, staticDurationMs) : staticDurationMs
        let ratio: Double = curDur > 0 ? max(0, min(1, Double(curPos) / Double(curDur))) : 0
        let remainingText = curDur > 0
            ? Formatters.remainingMinutesLabel(positionMs: curPos, durationMs: curDur)
            : "继续播放"
        let isPlayingNow = isLivePlayingTrack && progress.isPlaying

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                CoverImage(urlString: track.coverUrl, size: 70, cornerRadius: 11)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.25 : 0.08), radius: 5, y: 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(eyebrow)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)

                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !track.album.isEmpty {
                        Text(track.album)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 10) {
                Button(action: onPlayTap) {
                    HStack(spacing: 7) {
                        Image(systemName: isPlayingNow ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.primary)

                        if ratio > 0.01 && ratio < 0.99 {
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(palette.primary.opacity(0.22))
                                    .frame(width: 34, height: 3.5)
                                Capsule()
                                    .fill(palette.primary)
                                    .frame(width: max(4, 34 * ratio), height: 3.5)
                            }
                        }

                        Text(remainingText)
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(palette.primary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule(style: .continuous).fill(palette.primaryContainer))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.94))

                Spacer()

                Menu {
                    Button(action: onPlayTap) {
                        Label(isPlayingNow ? "暂停播放" : "继续播放", systemImage: isPlayingNow ? "pause.fill" : "play.fill")
                    }
                    if !track.albumKey.isEmpty {
                        Button(action: onOpenAlbum) {
                            Label("前往专辑", systemImage: "rectangle.stack")
                        }
                    }
                    if isLivePlayingTrack {
                        Button(action: onBookmark) {
                            Label("添加书签", systemImage: "bookmark")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .padding(14)
        .frame(width: 306)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.isDark ? palette.card : palette.cardHigh.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(palette.outline.opacity(palette.isDark ? 0.5 : 0.45), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: onCardTap)
    }
}

private struct PodcastsAlbumGridTile: View {
    let album: Album
    let stats: HomeAlbumStats?
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 7) {
                SquareCoverImage(urlString: album.coverUrl, maxPixel: 360, cornerRadius: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.08), radius: 7, y: 3)

                Text(album.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                let metaParts: [String] = {
                    var arr: [String] = []
                    if !album.artist.isEmpty { arr.append(album.artist) }
                    if let count = stats?.playCount, count > 0 {
                        arr.append(Formatters.playCount(count))
                    } else if album.total > 0 {
                        arr.append("\(album.total) 集")
                    }
                    return arr
                }()
                if !metaParts.isEmpty {
                    Text(metaParts.joined(separator: " · "))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }
}

private struct PodcastsRankingRow: View {
    let album: Album
    let stats: HomeAlbumStats?
    let rank: Int
    let onTap: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                    .foregroundStyle(rank <= 3 ? palette.primary : palette.textSecondary)
                    .frame(width: 24, alignment: .center)

                CoverImage(urlString: album.coverUrl, size: 58, cornerRadius: 10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(album.title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if !album.artist.isEmpty {
                            Text(album.artist)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                        }
                        if let score = stats?.score {
                            Text(String(format: "%.1f分", score))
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

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textSecondary.opacity(0.5))
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - iOS 17+ Scroll Snap Compatibility Helpers

private extension View {
    @ViewBuilder
    func compatScrollTargetLayout() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollTargetLayout()
        } else {
            self
        }
    }

    @ViewBuilder
    func compatScrollTargetBehaviorViewAligned() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollTargetBehavior(.viewAligned)
        } else {
            self
        }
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
                                    PodcastsFilterChip(title: cat.name, selected: vm.selectedCategoryId == cat.id, compact: true) {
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
                    PodcastsFilterChip(title: "精选", selected: vm.novelSubcategory == nil, compact: true) {
                        vm.selectNovelSubcategory(nil)
                        dismiss()
                    }
                    ForEach(vm.novelSubcategories) { sub in
                        PodcastsFilterChip(title: sub.name, selected: vm.novelSubcategory == sub.name, compact: true) {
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
