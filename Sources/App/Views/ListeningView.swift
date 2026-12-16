import SwiftUI
import UIKit

public struct ListeningView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    @State private var selectedTab: ListeningTabKey = .subscriptions
    @State private var filterText: String = ""
    @State private var showTabOrderSheet = false
    @State private var editingHistory = false
    @State private var selectedHistoryIds: Set<String> = []
    @State private var showDeleteHistoryConfirm = false
    @State private var expandedAlbumPositions: Set<String> = []

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            TabView(selection: $selectedTab) {
                ForEach(vm.listeningTabOrder) { tab in
                    tabBody(for: tab)
                        .tag(tab)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .background(palette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if let first = vm.listeningTabOrder.first, !vm.listeningTabOrder.contains(selectedTab) {
                selectedTab = first
            }
        }
        .sheet(isPresented: $showTabOrderSheet) {
            ListeningTabOrderSheet(vm: vm)
                .presentationDetents([.medium])
        }
        .alert("删除云端历史", isPresented: $showDeleteHistoryConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                let targets = vm.history.filter { selectedHistoryIds.contains($0.id) }
                vm.deleteHistoryRecords(targets)
                selectedHistoryIds.removeAll()
                editingHistory = false
            }
        } message: {
            Text("确定删除选中的 \(selectedHistoryIds.count) 条云端收听历史吗？")
        }
    }

    private var headerBar: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text("听书")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                Spacer()

                HStack(spacing: 0) {
                    Button {
                        showTabOrderSheet = true
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.90))
                    .accessibilityLabel("标签排序")

                    Button {
                        Task { await vm.refreshListening() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.90))
                    .accessibilityLabel("刷新听书动态")
                }
                .compatGlass(interactive: true, in: Capsule(style: .continuous))
                .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.06), radius: 6, y: 2)

                PodcastsAccountAvatarButton(vm: vm)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                TextField("筛选订阅、更新、历史与书签", text: $filterText)
                    .font(.subheadline)
                if !filterText.isEmpty {
                    Button { filterText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(palette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.cardHigh))
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.listeningTabOrder) { tab in
                        Button {
                            withAnimation(AppAnimation.snappy) {
                                selectedTab = tab
                            }
                        } label: {
                            let selected = selectedTab == tab
                            Text(tab.label)
                                .font(.subheadline.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : palette.textPrimary)
                                .padding(.horizontal, 15)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? palette.primary : palette.cardHigh)
                                )
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.95))
                        .onLongPressGesture {
                            showTabOrderSheet = true
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func tabBody(for tab: ListeningTabKey) -> some View {
        switch tab {
        case .subscriptions:
            if !vm.signedIn {
                signInPromptView(subtitle: "登录后同步喜马拉雅订阅专辑与最新剧集动态")
            } else {
                subscriptionsAndUpdatesTab
            }
        case .history:
            historyTab
        case .favorites:
            if !vm.signedIn {
                signInPromptView(subtitle: "登录后同步你在喜马拉雅收藏的声音")
            } else {
                favoritesTab
            }
        case .bookmarks:
            bookmarksTab
        }
    }

    private func signInPromptView(subtitle: String) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "headphones.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(palette.primary)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                vm.accountSheetOpen = true
            } label: {
                Text("前往登录")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 26)
                    .padding(.vertical, 11)
                    .background(Capsule(style: .continuous).fill(palette.primary))
            }
            .buttonStyle(PressableButtonStyle(scale: 0.96))
            Spacer()
            PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
        }
    }

    private func matchesFilter(_ fields: String...) -> Bool {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        return fields.contains { $0.lowercased().contains(q) }
    }

    private func seedAlbum(from track: Track) -> Album? {
        guard !track.albumKey.isEmpty else { return nil }
        return try? Album(
            rawId: track.albumKey,
            title: track.album,
            artist: track.artist,
            artistUid: track.artistUid,
            coverUrl: track.coverUrl
        )
    }

    // MARK: - Subscriptions & Updates

    private var subscriptionsAndUpdatesTab: some View {
        let filteredUpdates = vm.updates.filter { matchesFilter($0.track.title, $0.track.album, $0.track.artist) }
        let filteredSubs = vm.subscriptions.filter { matchesFilter($0.album.title, $0.album.artist, $0.latestTitle) }

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !vm.subscriptions.isEmpty && filterText.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("常听订阅")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(palette.textPrimary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 12) {
                                ForEach(vm.subscriptions.prefix(20)) { item in
                                    Button {
                                        vm.openAlbum(albumId: item.album.id, seed: item.album)
                                    } label: {
                                        VStack(spacing: 6) {
                                            ZStack(alignment: .topTrailing) {
                                                CoverImage(urlString: item.album.coverUrl, size: 72, cornerRadius: 12)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                                                    )
                                                if item.unreadCount > 0 {
                                                    Text(item.unreadCount > 99 ? "99+" : "\(item.unreadCount)")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 5.5)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(palette.primary))
                                                        .offset(x: 4, y: -4)
                                                }
                                            }
                                            Text(item.album.title)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                                .frame(width: 74)
                                        }
                                    }
                                    .buttonStyle(PressableButtonStyle())
                                }
                            }
                            .padding(.top, 4)
                        }
                        .compatScrollClipDisabled()
                    }
                }

                if !filteredUpdates.isEmpty {
                    HStack {
                        Text("最近更新")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text("\(filteredUpdates.count) 条")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.top, 4)

                    let grouped = groupByDay(filteredUpdates) { $0.publishedAt }
                    ForEach(grouped, id: \.day) { group in
                        Text(group.day)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.top, 2)

                        ForEach(group.items) { item in
                            let isPlayingThis = vm.playingTrack?.id == item.track.id
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    CoverImage(urlString: item.track.coverUrl, size: 54, cornerRadius: 10)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            if isPlayingThis {
                                                ListeningPlayingWave(progress: vm.progress, tint: UIColor(palette.primary))
                                                    .frame(width: 14, height: 12)
                                            }
                                            Text(item.track.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(isPlayingThis ? palette.primary : palette.textPrimary)
                                                .lineLimit(2)
                                        }
                                        HStack(spacing: 6) {
                                            Text(item.track.album)
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                            if vm.hasLocalDownload(item.track.id) { DownloadBadge() }
                                        }
                                    }
                                    Spacer()
                                    ListeningPlayButton(
                                        isPlayingThis: isPlayingThis,
                                        progress: vm.progress,
                                        size: 28,
                                        tint: palette.primary
                                    ) {
                                        if isPlayingThis {
                                            vm.togglePlayback()
                                        } else {
                                            vm.playUpdates(startingAt: item.track)
                                        }
                                    }
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if !item.track.albumKey.isEmpty {
                                        vm.openAlbum(albumId: item.track.albumKey, seed: seedAlbum(from: item.track))
                                    }
                                }
                                Divider().padding(.leading, 66).opacity(0.55)
                            }
                        }
                    }

                    if vm.updatesHasMore {
                        Button("加载更多更新") { vm.loadMoreUpdates() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                            .buttonStyle(.plain)
                    }
                }

                if !filteredSubs.isEmpty {
                    HStack {
                        Text("全部订阅")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Text("\(filteredSubs.count) 张专辑")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.top, filteredUpdates.isEmpty ? 2 : 8)

                    let groupedSubs = groupByDay(filteredSubs) { $0.updatedAt }
                    ForEach(groupedSubs, id: \.day) { group in
                        Text(group.day)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.top, 2)

                        ForEach(group.items) { item in
                            let total = max(item.album.total, vm.subscriptionTotals[item.album.id] ?? 0)
                            VStack(spacing: 0) {
                                HStack(spacing: 12) {
                                    CoverImage(urlString: item.album.coverUrl, size: 62, cornerRadius: 11)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.album.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.textPrimary)
                                            .lineLimit(1)
                                        if !item.latestTitle.isEmpty {
                                            Text(item.latestTitle)
                                                .font(.caption)
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        HStack(spacing: 8) {
                                            if item.unreadCount > 0 {
                                                Text("未听 \(item.unreadCount) 集")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(palette.primary)
                                            }
                                            if total > 0 {
                                                Text("共 \(total) 集")
                                                    .font(.caption2)
                                                    .foregroundStyle(palette.textSecondary)
                                            }
                                        }
                                    }
                                    Spacer()
                                    Button("退订") {
                                        vm.setSubscribed(albumId: item.album.id, subscribed: false)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(palette.cardHigh))
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    vm.openAlbum(albumId: item.album.id, seed: item.album)
                                }
                                Divider().padding(.leading, 74).opacity(0.55)
                            }
                        }
                    }

                    if vm.subscriptionsHasMore {
                        Button("加载更多订阅") { vm.loadMoreSubscriptions() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                            .buttonStyle(.plain)
                    }
                } else if filteredUpdates.isEmpty {
                    Text(filterText.isEmpty ? "暂无订阅专辑，可在专辑页点击「+」订阅" : "没有找到匹配的订阅或更新")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
        }
        .refreshable { await vm.refreshListening() }
    }

    // MARK: - History (Supports Both Cloud History & Guest Local Positions!)

    private var historyTab: some View {
        let cloudFiltered = vm.history.filter { matchesFilter($0.track.title, $0.track.album, $0.track.artist) }
        let localOnly: [HistoryRecord] = {
            let cloudAlbumKeys = Set(vm.history.map { $0.track.albumKey })
            return vm.localPositions
                .filter { !cloudAlbumKeys.contains($0.key) }
                .compactMap { $0.value.max(by: { $0.at < $1.at }) }
                .sorted { $0.at > $1.at }
                .map { HistoryRecord(track: $0.track, positionSeconds: $0.positionSeconds, updatedAt: $0.at) }
                .filter { matchesFilter($0.track.title, $0.track.album, $0.track.artist) }
        }()
        let combined = vm.signedIn ? (cloudFiltered + localOnly) : localOnly

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("共 \(combined.count) 条收听记录")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    if vm.signedIn {
                        if editingHistory && !selectedHistoryIds.isEmpty {
                            Button("删除(\(selectedHistoryIds.count))", role: .destructive) {
                                showDeleteHistoryConfirm = true
                            }
                            .font(.caption.weight(.semibold))
                        }
                        Button(editingHistory ? "完成" : "编辑") {
                            editingHistory.toggle()
                            if !editingHistory { selectedHistoryIds.removeAll() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.primary)
                    }
                }
                .padding(.vertical, 8)

                if combined.isEmpty {
                    Text(vm.signedIn ? "暂无收听历史" : "暂无本机收听记录，开始播放任意节目后将自动记住进度")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                }

                ForEach(combined) { rec in
                    let isPlayingThis = vm.playingTrack?.id == rec.track.id
                    let extraPositions = (vm.localPositions[rec.track.albumKey] ?? [])
                        .filter { $0.track.id != rec.track.id }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            if editingHistory {
                                Image(systemName: selectedHistoryIds.contains(rec.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selectedHistoryIds.contains(rec.id) ? palette.primary : palette.textSecondary)
                            }
                            CoverImage(urlString: rec.track.coverUrl, size: 54, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    if isPlayingThis {
                                        ListeningPlayingWave(progress: vm.progress, tint: UIColor(palette.primary))
                                            .frame(width: 14, height: 12)
                                    }
                                    Text(rec.track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isPlayingThis ? palette.primary : palette.textPrimary)
                                        .lineLimit(2)
                                }
                                HStack(spacing: 6) {
                                    Text(rec.track.album)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                    Text("听到 \(Formatters.durationSeconds(rec.positionSeconds))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(palette.primary)
                                    if vm.hasLocalDownload(rec.track.id) { DownloadBadge() }
                                }
                                if rec.track.duration > 0 {
                                    ProgressView(value: max(0, min(1, rec.positionSeconds / rec.track.duration)))
                                        .tint(palette.primary)
                                }
                            }
                            Spacer()
                            if !editingHistory {
                                ListeningPlayButton(
                                    isPlayingThis: isPlayingThis,
                                    progress: vm.progress,
                                    size: 28,
                                    tint: palette.primary
                                ) {
                                    if isPlayingThis {
                                        vm.togglePlayback()
                                    } else {
                                        vm.playInAlbum(rec.track, resumePositionMs: Int64(rec.positionSeconds * 1000))
                                    }
                                }
                            }
                        }

                        if !extraPositions.isEmpty && !editingHistory {
                            let expanded = expandedAlbumPositions.contains(rec.track.albumKey)
                            Button {
                                if expanded {
                                    expandedAlbumPositions.remove(rec.track.albumKey)
                                } else {
                                    expandedAlbumPositions.insert(rec.track.albumKey)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("这本书还有 \(extraPositions.count) 个本地位置")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                        .font(.caption2)
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .buttonStyle(.plain)

                            if expanded {
                                ForEach(extraPositions) { pos in
                                    Button {
                                        vm.playInAlbum(pos.track, resumePositionMs: Int64(pos.positionSeconds * 1000))
                                    } label: {
                                        HStack {
                                            Text(pos.track.title)
                                                .font(.caption)
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(Formatters.durationSeconds(pos.positionSeconds))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(palette.primary)
                                        }
                                        .padding(.vertical, 5)
                                        .padding(.horizontal, 10)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(palette.cardHigh))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if editingHistory {
                            if selectedHistoryIds.contains(rec.id) {
                                selectedHistoryIds.remove(rec.id)
                            } else {
                                selectedHistoryIds.insert(rec.id)
                            }
                        } else if !rec.track.albumKey.isEmpty {
                            vm.openAlbum(albumId: rec.track.albumKey, seed: seedAlbum(from: rec.track))
                        }
                    }

                    Divider().padding(.leading, 66).opacity(0.55)
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
        }
        .refreshable { await vm.refreshListening() }
    }

    // MARK: - Favorites

    private var favoritesTab: some View {
        let filtered = vm.favorites.filter { matchesFilter($0.title, $0.album, $0.artist) }
        return ScrollView {
            LazyVStack(spacing: 0) {
                if filtered.isEmpty {
                    Text(filterText.isEmpty ? "暂无收藏的声音" : "没有找到匹配的收藏声音")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.top, 48)
                }
                ForEach(filtered) { track in
                    let isPlayingThis = vm.playingTrack?.id == track.id
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            CoverImage(urlString: track.coverUrl, size: 54, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    if isPlayingThis {
                                        ListeningPlayingWave(progress: vm.progress, tint: UIColor(palette.primary))
                                            .frame(width: 14, height: 12)
                                    }
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isPlayingThis ? palette.primary : palette.textPrimary)
                                        .lineLimit(2)
                                }
                                HStack(spacing: 6) {
                                    Text(track.album)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                    if vm.hasLocalDownload(track.id) { DownloadBadge() }
                                }
                            }
                            Spacer()
                            Button {
                                vm.setFavorite(track, favorite: false)
                            } label: {
                                Image(systemName: "heart.fill")
                                    .foregroundStyle(palette.primary)
                            }
                            .buttonStyle(.plain)

                            ListeningPlayButton(
                                isPlayingThis: isPlayingThis,
                                progress: vm.progress,
                                size: 26,
                                tint: palette.primary
                            ) {
                                if isPlayingThis {
                                    vm.togglePlayback()
                                } else {
                                    vm.playInAlbum(track)
                                }
                            }
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !track.albumKey.isEmpty {
                                vm.openAlbum(albumId: track.albumKey, seed: seedAlbum(from: track))
                            }
                        }
                        Divider().padding(.leading, 66).opacity(0.55)
                    }
                }
                if vm.favoritesHasMore {
                    Button("加载更多收藏") { vm.loadMoreFavorites() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                        .padding(.top, 10)
                        .buttonStyle(.plain)
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
        }
        .refreshable { await vm.refreshListening() }
    }

    // MARK: - Bookmarks

    private var bookmarksTab: some View {
        let filtered = vm.bookmarks.filter { matchesFilter($0.track.title, $0.track.album, $0.track.artist) }
        return ScrollView {
            LazyVStack(spacing: 0) {
                if filtered.isEmpty {
                    Text("暂无书签，可在播放页菜单「...」中随时添加声音书签")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, 48)
                }
                ForEach(filtered) { bm in
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            CoverImage(urlString: bm.track.coverUrl, size: 54, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(bm.track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Text("书签 \(Formatters.durationMs(bm.positionMs))")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(palette.onPrimaryContainer)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(palette.primaryContainer))
                                    Text(bm.track.album)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                    if vm.hasLocalDownload(bm.track.id) { DownloadBadge() }
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                vm.removeBookmark(trackId: bm.track.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                vm.playInAlbum(bm.track, resumePositionMs: bm.positionMs)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(palette.primary)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }
                        .padding(.vertical, 10)
                        Divider().padding(.leading, 66).opacity(0.55)
                    }
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
        }
    }

    private func groupByDay<T>(_ items: [T], timestamp: (T) -> Int64) -> [(day: String, items: [T])] {
        var order: [String] = []
        var map: [String: [T]] = [:]
        for item in items {
            let key = Formatters.dayHeader(timestamp(item))
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(item)
        }
        return order.map { ($0, map[$0] ?? []) }
    }
}

private struct ListeningTabOrderSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(vm.listeningTabOrder.enumerated()), id: \.element.id) { idx, tab in
                    HStack {
                        Text("\(idx + 1). \(tab.label)")
                        Spacer()
                        Button {
                            var next = vm.listeningTabOrder
                            next.swapAt(idx, idx - 1)
                            vm.setListeningTabOrder(next)
                        } label: {
                            Image(systemName: "arrow.up")
                        }
                        .disabled(idx == 0)
                        .buttonStyle(.borderless)

                        Button {
                            var next = vm.listeningTabOrder
                            next.swapAt(idx, idx + 1)
                            vm.setListeningTabOrder(next)
                        } label: {
                            Image(systemName: "arrow.down")
                        }
                        .disabled(idx == vm.listeningTabOrder.count - 1)
                        .buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("听书标签排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("恢复默认") { vm.setListeningTabOrder(ListeningTabKey.allCases) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct ListeningPlayingWave: View {
    @ObservedObject var progress: PlaybackProgressStore
    let tint: UIColor

    var body: some View {
        PlayingIndicator(isPlaying: progress.isPlaying, color: tint)
    }
}

private struct ListeningPlayButton: View {
    let isPlayingThis: Bool
    @ObservedObject var progress: PlaybackProgressStore
    let size: CGFloat
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlayingThis && progress.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: size))
                .foregroundStyle(tint)
        }
        .buttonStyle(PressableButtonStyle())
    }
}
