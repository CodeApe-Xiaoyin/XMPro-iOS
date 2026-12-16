import SwiftUI

// MARK: - Apple Podcasts Search & Browse Tab ("搜索")

public struct SearchTabView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @FocusState private var searchFocused: Bool

    private let twoColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    private struct BrowseCategoryCard: Identifiable {
        let id: String
        let title: String
        let spec: CollectionRouteSpec
        let icon: String
        let colors: [Color]
    }

    private let browseCategories: [BrowseCategoryCard] = [
        BrowseCategoryCard(
            id: "charts",
            title: "热门榜单",
            spec: .hotChart,
            icon: "chart.line.uptrend.xyaxis",
            colors: [Color(argb: 0xFFD946EF), Color(argb: 0xFF9333EA)]
        ),
        BrowseCategoryCard(
            id: "audiobooks",
            title: "有声小说",
            spec: CollectionRouteSpec(title: "有声小说", subtitle: "全站热门有声书", mode: .categoryHub, categoryId: 3, subcategory: nil, sort: 1, themePrimaryArgb: 0xFFFF5B37, themeSecondaryArgb: 0xFFD93226, themeIcon: "book.closed.fill"),
            icon: "book.closed.fill",
            colors: [Color(argb: 0xFFFF5B37), Color(argb: 0xFFD93226)]
        ),
        BrowseCategoryCard(
            id: "fantasy",
            title: "玄幻奇幻",
            spec: CollectionRouteSpec(title: "玄幻奇幻", subtitle: "东方玄幻与异世大作", mode: .categoryHub, categoryId: 3, subcategory: "幻想", sort: 1, themePrimaryArgb: 0xFF8C2CF8, themeSecondaryArgb: 0xFF5B14C5, themeIcon: "sparkles"),
            icon: "sparkles",
            colors: [Color(argb: 0xFF8C2CF8), Color(argb: 0xFF5B14C5)]
        ),
        BrowseCategoryCard(
            id: "wuxia",
            title: "武侠仙侠",
            spec: CollectionRouteSpec(title: "武侠仙侠", subtitle: "江湖豪情与修仙经典", mode: .categoryHub, categoryId: 3, subcategory: "武侠", sort: 1, themePrimaryArgb: 0xFFFF6B35, themeSecondaryArgb: 0xFFD92D20, themeIcon: "flame.fill"),
            icon: "flame.fill",
            colors: [Color(argb: 0xFFFF6B35), Color(argb: 0xFFD92D20)]
        ),
        BrowseCategoryCard(
            id: "suspense",
            title: "悬疑推理",
            spec: CollectionRouteSpec(title: "悬疑推理", subtitle: "高能烧脑与惊悚探案", mode: .categoryHub, categoryId: 3, subcategory: "悬疑", sort: 1, themePrimaryArgb: 0xFFE11D48, themeSecondaryArgb: 0xFF9F1239, themeIcon: "eye.fill"),
            icon: "eye.fill",
            colors: [Color(argb: 0xFFE11D48), Color(argb: 0xFF9F1239)]
        ),
        BrowseCategoryCard(
            id: "urban",
            title: "都市现代",
            spec: CollectionRouteSpec(title: "都市现代", subtitle: "热血逆袭与职场人生", mode: .categoryHub, categoryId: 3, subcategory: "都市", sort: 1, themePrimaryArgb: 0xFF2563EB, themeSecondaryArgb: 0xFF1D4ED8, themeIcon: "building.2.fill"),
            icon: "building.2.fill",
            colors: [Color(argb: 0xFF2563EB), Color(argb: 0xFF1D4ED8)]
        ),
        BrowseCategoryCard(
            id: "crosstalk",
            title: "相声评书",
            spec: CollectionRouteSpec(title: "相声评书", subtitle: "精选茶馆名家与口碑合集", mode: .categoryHub, categoryId: 12, subcategory: nil, sort: 1, themePrimaryArgb: 0xFFF59E0B, themeSecondaryArgb: 0xFFC96A04, themeIcon: "theatermasks.fill"),
            icon: "theatermasks.fill",
            colors: [Color(argb: 0xFFF59E0B), Color(argb: 0xFFC96A04)]
        ),
        BrowseCategoryCard(
            id: "history",
            title: "历史人文",
            spec: CollectionRouteSpec(title: "历史人文", subtitle: "品读历史与文化经典", mode: .categoryHub, categoryId: 9, subcategory: nil, sort: 1, themePrimaryArgb: 0xFF5856D6, themeSecondaryArgb: 0xFF342EA3, themeIcon: "building.columns.fill"),
            icon: "building.columns.fill",
            colors: [Color(argb: 0xFF5856D6), Color(argb: 0xFF342EA3)]
        ),
        BrowseCategoryCard(
            id: "business",
            title: "商业财经",
            spec: CollectionRouteSpec(title: "商业财经", subtitle: "商界财经与投资洞察", mode: .categoryHub, categoryId: 8, subcategory: nil, sort: 1, themePrimaryArgb: 0xFF00B82B, themeSecondaryArgb: 0xFF008F1F, themeIcon: "chart.bar.fill"),
            icon: "chart.bar.fill",
            colors: [Color(argb: 0xFF00B82B), Color(argb: 0xFF008F1F)]
        ),
        BrowseCategoryCard(
            id: "sleep",
            title: "助眠音乐",
            spec: CollectionRouteSpec(title: "助眠音乐", subtitle: "轻音乐与冥想疗愈", mode: .categoryHub, categoryId: 2, subcategory: "轻音乐", sort: 1, themePrimaryArgb: 0xFF0EA5E9, themeSecondaryArgb: 0xFF0369A1, themeIcon: "moon.stars.fill"),
            icon: "moon.stars.fill",
            colors: [Color(argb: 0xFF0EA5E9), Color(argb: 0xFF0369A1)]
        ),
        BrowseCategoryCard(
            id: "drama",
            title: "广播剧",
            spec: CollectionRouteSpec(title: "广播剧", subtitle: "精品多人剧与声音剧场", mode: .categoryHub, categoryId: 15, subcategory: nil, sort: 1, themePrimaryArgb: 0xFFE0249A, themeSecondaryArgb: 0xFFA2146E, themeIcon: "waveform.circle.fill"),
            icon: "waveform.circle.fill",
            colors: [Color(argb: 0xFFE0249A), Color(argb: 0xFFA2146E)]
        ),
        BrowseCategoryCard(
            id: "kids",
            title: "儿童故事",
            spec: CollectionRouteSpec(title: "儿童故事", subtitle: "睡前童话与科普启蒙", mode: .categoryHub, categoryId: 6, subcategory: nil, sort: 1, themePrimaryArgb: 0xFF10B981, themeSecondaryArgb: 0xFF047857, themeIcon: "face.smiling.fill"),
            icon: "face.smiling.fill",
            colors: [Color(argb: 0xFF10B981), Color(argb: 0xFF047857)]
        ),
    ]

    private var looksLikeImportUrl: Bool {
        let q = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return q.hasPrefix("http://") || q.hasPrefix("https://") || q.contains(".xml") || q.contains("ximalaya.com/album/")
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                searchBar
                    .padding(.horizontal, 16)

                if looksLikeImportUrl {
                    urlQuickImportBanner
                        .padding(.horizontal, 16)
                }

                if vm.searchActive {
                    searchResultsContent
                } else {
                    browseCategoriesContent
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Header & Search Field

    private var headerBar: some View {
        HStack(alignment: .center) {
            Text("搜索")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            PodcastsAccountAvatarButton(vm: vm)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(palette.textSecondary)

                TextField("节目、专辑和单集", text: $vm.searchQuery)
                    .font(.system(size: 16))
                    .foregroundStyle(palette.textPrimary)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit {
                        vm.performSearch()
                    }

                if !vm.searchQuery.isEmpty {
                    Button {
                        vm.clearSearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.cardHigh)
            )

            if searchFocused || vm.searchActive {
                Button("取消") {
                    searchFocused = false
                    vm.clearSearch()
                }
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(palette.primary)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(AppAnimation.quick, value: searchFocused || vm.searchActive)
    }

    private var urlQuickImportBanner: some View {
        Button {
            let candidate = vm.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                do {
                    let imported = try await vm.importAlbumFromUrl(candidate)
                    vm.clearSearch()
                    vm.destination = .library
                    vm.openCustomAlbum(id: imported.id)
                } catch {
                    vm.showToast(error.localizedDescription)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("将此链接作为 RSS / URL 专辑添加到资料库")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text(vm.searchQuery)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                if vm.customAlbumImporting {
                    ProgressView().scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(palette.primary)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.primaryContainer)
            )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
    }

    // MARK: - 2-Column Vibrant Gradient Browse Categories (Matching Apple Podcasts Search)

    private var browseCategoriesContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("浏览分类")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 16)

            LazyVGrid(columns: twoColumns, spacing: 12) {
                ForEach(browseCategories) { cat in
                    Button {
                        searchFocused = false
                        vm.openCollection(cat.spec)
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(
                                colors: cat.colors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )

                            // Translucent decorative icon watermark (top-right / trailing)
                            Image(systemName: cat.icon)
                                .font(.system(size: 52, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.22))
                                .rotationEffect(.degrees(-12))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .padding(.top, 10)
                                .padding(.trailing, 10)

                            Text(cat.title)
                                .font(.system(size: 16.5, weight: .bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                                .padding(.horizontal, 13)
                                .padding(.bottom, 12)
                        }
                        .frame(height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: cat.colors.first?.opacity(palette.isDark ? 0.20 : 0.16) ?? .clear, radius: 6, y: 3)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Live Search Results

    @ViewBuilder
    private var searchResultsContent: some View {
        // Kind segmented switcher
        Picker("搜索类型", selection: Binding(
            get: { vm.searchKind },
            set: { vm.performSearch(kind: $0) }
        )) {
            Text("专辑与节目").tag("album")
            Text("单集声音").tag("track")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)

        if let err = vm.searchError {
            HStack {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Spacer()
                Button("重试") { vm.performSearch() }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.primary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
            .padding(.horizontal, 16)
        }

        if vm.searchKind == "album" {
            if vm.searchAlbums.isEmpty && !vm.searchLoading && vm.searchError == nil {
                Text("未找到相关专辑，试试其他关键词")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 44)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(vm.searchAlbums.enumerated()), id: \.element.id) { idx, album in
                        Button {
                            vm.openAlbum(albumId: album.id, seed: album)
                        } label: {
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    CoverImage(urlString: album.coverUrl, size: 62, cornerRadius: 10)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                                        )

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(album.title)
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        HStack(spacing: 6) {
                                            if !album.artist.isEmpty {
                                                Text(album.artist)
                                                    .font(.caption)
                                                    .foregroundStyle(palette.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            if album.total > 0 {
                                                Text("· \(album.total) 集")
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.textSecondary.opacity(0.55))
                                }
                                .padding(.vertical, 10)

                                Divider()
                                    .padding(.leading, 74)
                                    .opacity(0.55)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .onAppear {
                            if idx >= vm.searchAlbums.count - 4 && vm.searchHasMore && !vm.searchLoading {
                                vm.searchMore()
                            }
                        }
                    }
                }
            }
        } else {
            if vm.searchTracks.isEmpty && !vm.searchLoading && vm.searchError == nil {
                Text("未找到相关声音，试试其他关键词")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 44)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(vm.searchTracks.enumerated()), id: \.element.id) { idx, track in
                        let isCurrent = vm.playingTrack?.id == track.id
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                CoverImage(urlString: track.coverUrl, size: 54, cornerRadius: 9)
                                    .onTapGesture {
                                        if !track.albumKey.isEmpty {
                                            let seed = try? Album(
                                                rawId: track.albumKey,
                                                title: track.album,
                                                artist: track.artist,
                                                coverUrl: track.coverUrl
                                            )
                                            vm.openAlbum(albumId: track.albumKey, seed: seed)
                                        }
                                    }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(track.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(isCurrent ? palette.primary : palette.textPrimary)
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
                                        if vm.hasLocalDownload(track.id) {
                                            DownloadBadge()
                                        }
                                    }
                                }

                                Spacer(minLength: 4)

                                Button {
                                    if isCurrent {
                                        vm.togglePlayback()
                                    } else {
                                        vm.playInAlbum(track)
                                    }
                                } label: {
                                    Image(systemName: (isCurrent && vm.progress.isPlaying) ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 26))
                                        .foregroundStyle(palette.primary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vm.playInAlbum(track)
                            }

                            Divider()
                                .padding(.leading, 66)
                                .opacity(0.55)
                        }
                        .padding(.horizontal, 16)
                        .onAppear {
                            if idx >= vm.searchTracks.count - 4 && vm.searchHasMore && !vm.searchLoading {
                                vm.searchMore()
                            }
                        }
                    }
                }
            }
        }

        if vm.searchLoading {
            HStack { Spacer(); ProgressView(); Spacer() }.padding()
        } else if vm.searchHasMore {
            Button("加载更多") { vm.searchMore() }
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
