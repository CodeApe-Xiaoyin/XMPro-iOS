import SwiftUI
import UIKit

// MARK: - Apple Podcasts Library Tab ("资料库")

public struct LibraryView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette
    @State private var refreshingAll = false

    private let twoColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    private struct RecentShowItem: Identifiable {
        enum Backing {
            case custom(CustomPodcastAlbum)
            case subscription(SubscriptionItem)
        }
        let id: String
        let title: String
        let coverUrl: String?
        let subtitle: String
        let updatedAtMs: Int64
        let badge: String?
        let backing: Backing
    }

    private var recentShows: [RecentShowItem] {
        var items: [RecentShowItem] = []
        var seenXmlyIds: Set<String> = []

        for album in vm.customAlbums {
            if let xmlyId = album.ximalayaAlbumId {
                seenXmlyIds.insert(xmlyId)
            }
            let dateStr = Formatters.shortDate(album.updatedAtMs)
            let subtitle: String
            if !dateStr.isEmpty {
                subtitle = "更新时间：\(dateStr)"
            } else if album.episodeCount > 0 {
                subtitle = "共 \(album.episodeCount) 集"
            } else {
                subtitle = album.kind == .rss ? "RSS 订阅" : "URL 专辑"
            }
            let badge: String? = {
                switch album.kind {
                case .rss: return "RSS"
                case .direct: return "直链"
                case .ximalaya: return nil
                }
            }()
            items.append(RecentShowItem(
                id: "custom:\(album.id)",
                title: album.title,
                coverUrl: album.coverUrl,
                subtitle: subtitle,
                updatedAtMs: album.updatedAtMs,
                badge: badge,
                backing: .custom(album)
            ))
        }

        for sub in vm.subscriptions where !seenXmlyIds.contains(sub.album.id) {
            let dateStr = Formatters.shortDate(sub.updatedAt)
            let subtitle = dateStr.isEmpty
                ? (sub.latestTitle.isEmpty ? "已订阅节目" : sub.latestTitle)
                : "更新时间：\(dateStr)"
            items.append(RecentShowItem(
                id: "sub:\(sub.album.id)",
                title: sub.album.title,
                coverUrl: sub.album.coverUrl,
                subtitle: subtitle,
                updatedAtMs: sub.updatedAt,
                badge: sub.unreadCount > 0 ? "\(min(sub.unreadCount, 99)) 新" : nil,
                backing: .subscription(sub)
            ))
        }

        return items.sorted { $0.updatedAtMs > $1.updatedAtMs }
    }

    private var showsCount: Int {
        let customXmlyIds = Set(vm.customAlbums.compactMap { $0.ximalayaAlbumId })
        let extraSubs = vm.subscriptions.filter { !customXmlyIds.contains($0.album.id) }.count
        return vm.customAlbums.count + extraSubs
    }

    private var savedCount: Int {
        vm.bookmarks.count + vm.favorites.count
    }

    private var downloadedCount: Int {
        vm.downloads.filter { $0.state == .done }.count
    }

    private var latestEpisodesCount: Int {
        let rssCount = vm.customAlbums.reduce(0) { $0 + min($1.episodes.count, 10) }
        return rssCount + vm.updates.count
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                libraryNavList
                    .padding(.horizontal, 16)

                recentUpdatesSection
                    .padding(.horizontal, 16)
                    .padding(.top, 26)

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await refreshLibraryAll()
        }
    }

    // MARK: - Top Header (Matching Apple Podcasts Library)

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("资料库")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            Spacer()

            HStack(spacing: 0) {
                Button {
                    vm.addUrlSheetOpen = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.90))
                .accessibilityLabel("通过 URL 或 RSS 添加专辑")

                Menu {
                    Button {
                        vm.addUrlSheetOpen = true
                    } label: {
                        Label("通过 URL / RSS 添加专辑", systemImage: "link.badge.plus")
                    }

                    if !vm.customAlbums.isEmpty {
                        Button {
                            Task { await refreshLibraryAll() }
                        } label: {
                            Label("刷新全部 RSS 订阅", systemImage: "arrow.clockwise")
                        }
                    }

                    Divider()

                    Button {
                        vm.accountSheetOpen = true
                    } label: {
                        Label("账号与设置", systemImage: "gearshape")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 38, height: 38)
                }
                .accessibilityLabel("资料库更多操作")
            }
            .compatGlass(interactive: true, in: Capsule(style: .continuous))
            .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.06), radius: 6, y: 2)

            PodcastsAccountAvatarButton(vm: vm)
        }
    }

    // MARK: - Apple Podcasts Purple-Icon Navigation List

    private var libraryNavList: some View {
        VStack(spacing: 0) {
            NavigationLink {
                LibraryShowsView(vm: vm)
            } label: {
                libraryMenuRow(icon: "square.stack", title: "节目", count: showsCount)
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 40).opacity(0.65)

            NavigationLink {
                LibrarySavedView(vm: vm)
            } label: {
                libraryMenuRow(icon: "bookmark", title: "已保存", count: savedCount)
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 40).opacity(0.65)

            NavigationLink {
                DownloadsView(vm: vm)
            } label: {
                libraryMenuRow(icon: "arrow.down.circle", title: "已下载", count: downloadedCount)
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 40).opacity(0.65)

            NavigationLink {
                LibraryLatestView(vm: vm)
            } label: {
                libraryMenuRow(icon: "clock", title: "最新单集", count: latestEpisodesCount)
            }
            .buttonStyle(.plain)

            Divider().padding(.leading, 40).opacity(0.65)

            Button {
                vm.addUrlSheetOpen = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "link.badge.plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(palette.primary)
                        .frame(width: 26, alignment: .center)

                    Text("通过 URL / RSS 添加专辑")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(palette.primary)

                    Spacer()

                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(palette.primary.opacity(0.85))
                }
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().opacity(0.65)
        }
    }

    private func libraryMenuRow(icon: String, title: String, count: Int) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(palette.primary)
                .frame(width: 26, alignment: .center)

            Text(title)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(palette.textPrimary)

            Spacer()

            if count > 0 {
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.textSecondary)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textSecondary.opacity(0.55))
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    // MARK: - Recently Updated 2-Column Square Grid

    @ViewBuilder
    private var recentUpdatesSection: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("最近更新")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            if refreshingAll {
                ProgressView()
                    .scaleEffect(0.85)
            } else if !vm.customAlbums.isEmpty {
                Button("刷新 RSS") {
                    Task { await refreshLibraryAll() }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.primary)
            }
        }
        .padding(.bottom, 14)

        if recentShows.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(palette.primary)
                    .padding(.top, 8)

                Text("资料库还没有节目")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)

                Text("支持通过播客 RSS 订阅链接、网页地址、音频直链或喜马拉雅专辑链接添加到你的专属资料库。")
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)

                HStack(spacing: 12) {
                    Button {
                        vm.addUrlSheetOpen = true
                    } label: {
                        Label("添加 URL / RSS", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Capsule(style: .continuous).fill(palette.primary))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))

                    Button {
                        vm.destination = .search
                    } label: {
                        Text("去搜索发现")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Capsule(style: .continuous).fill(palette.primaryContainer))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.96))
                }
                .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(palette.cardHigh.opacity(palette.isDark ? 0.65 : 0.7))
            )
        } else {
            LazyVGrid(columns: twoColumns, spacing: 20) {
                ForEach(recentShows) { item in
                    recentShowTile(item)
                }
            }
        }
    }

    private func recentShowTile(_ item: RecentShowItem) -> some View {
        Button {
            switch item.backing {
            case .custom(let album):
                vm.openCustomAlbum(id: album.id)
            case .subscription(let sub):
                vm.openAlbum(albumId: sub.album.id, seed: sub.album)
            }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    SquareCoverImage(urlString: item.coverUrl, maxPixel: 380, cornerRadius: 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(palette.isDark ? 0.30 : 0.08), radius: 8, y: 3)

                    if let badge = item.badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule(style: .continuous).fill(palette.primary))
                            .padding(8)
                    }
                }

                Text(item.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(item.subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
        .contextMenu {
            switch item.backing {
            case .custom(let album):
                if album.kind != .direct {
                    Button {
                        Task { await vm.refreshCustomAlbum(album) }
                    } label: {
                        Label("刷新订阅", systemImage: "arrow.clockwise")
                    }
                }
                Button {
                    UIPasteboard.general.string = album.sourceUrl
                    vm.showToast("已复制源链接")
                } label: {
                    Label("复制源链接", systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    vm.removeCustomAlbum(id: album.id)
                } label: {
                    Label("从资料库移除", systemImage: "trash")
                }
            case .subscription(let sub):
                Button {
                    vm.openAlbum(albumId: sub.album.id, seed: sub.album)
                } label: {
                    Label("打开专辑", systemImage: "rectangle.stack")
                }
                Button(role: .destructive) {
                    vm.setSubscribed(albumId: sub.album.id, subscribed: false)
                } label: {
                    Label("取消订阅", systemImage: "minus.circle")
                }
            }
        }
    }

    private func refreshLibraryAll() async {
        guard !refreshingAll else { return }
        refreshingAll = true
        defer { refreshingAll = false }
        if vm.signedIn {
            await vm.refreshListening()
        }
        for album in vm.customAlbums where album.kind != .direct {
            await vm.refreshCustomAlbum(album)
        }
    }
}

// MARK: - Add Album by URL / RSS Sheet

public struct AddUrlAlbumSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var urlText: String = ""
    @State private var customTitle: String = ""
    @State private var errorMessage: String?
    @FocusState private var urlFocused: Bool

    public init(vm: MainViewModel) {
        self.vm = vm
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField(
                            "输入 RSS 订阅地址、播客网页、音频直链或喜马拉雅专辑链接",
                            text: $urlText,
                            axis: .vertical
                        )
                        .lineLimit(2...5)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .focused($urlFocused)
                        .font(.subheadline)

                        HStack(spacing: 10) {
                            Button {
                                if let str = UIPasteboard.general.string, !str.isEmpty {
                                    urlText = str.trimmingCharacters(in: .whitespacesAndNewlines)
                                    errorMessage = nil
                                } else {
                                    vm.showToast("剪贴板为空")
                                }
                            } label: {
                                Label("粘贴链接", systemImage: "doc.on.clipboard")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(palette.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(palette.primaryContainer))
                            }
                            .buttonStyle(.plain)

                            if !urlText.isEmpty {
                                Button("清空") {
                                    urlText = ""
                                    errorMessage = nil
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textSecondary)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    TextField("自定义专辑名称（可选，留空自动解析）", text: $customTitle)
                        .font(.subheadline)
                } header: {
                    Text("URL / RSS 地址")
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text("支持多行音频直链同时粘贴，将自动合并为一张可连续播放的专辑。")
                    }
                }

                Section("支持的来源格式") {
                    supportRow(
                        icon: "dot.radiowaves.up.forward",
                        title: "播客 RSS / Atom 订阅源",
                        detail: "如 https://feeds.example.com/podcast.xml（支持 iTunes 标签与定时刷新）"
                    )
                    supportRow(
                        icon: "globe",
                        title: "播客节目网页",
                        detail: "自动嗅探页面内嵌的 RSS / Atom 订阅链接"
                    )
                    supportRow(
                        icon: "waveform",
                        title: "音频直链",
                        detail: "支持 .mp3 / .m4a / .aac / .flac / .wav / .m3u8，支持离线下载与续播"
                    )
                    supportRow(
                        icon: "books.vertical",
                        title: "喜马拉雅专辑链接或数字 ID",
                        detail: "如 https://www.ximalaya.com/album/129777333，一键收入资料库"
                    )
                }

                if vm.customAlbumImporting {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("正在解析订阅源与剧集信息…")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
            .navigationTitle("通过 URL 添加节目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(vm.customAlbumImporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        submitImport()
                    }
                    .fontWeight(.semibold)
                    .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.customAlbumImporting)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    urlFocused = true
                }
            }
        }
    }

    private func supportRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.primary)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func submitImport() {
        let input = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        errorMessage = nil
        Task {
            do {
                let imported = try await vm.importAlbumFromUrl(
                    input,
                    customTitle: customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                dismiss()
                vm.destination = .library
                vm.openCustomAlbum(id: imported.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Custom RSS / Direct-URL Show Page

public struct CustomAlbumView: View {
    @ObservedObject var vm: MainViewModel
    public let albumId: String

    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var filterText: String = ""
    @State private var showDeleteConfirm = false
    @State private var showFullIntro = false

    public init(vm: MainViewModel, albumId: String) {
        self.vm = vm
        self.albumId = albumId
    }

    private var album: CustomPodcastAlbum? {
        vm.customAlbums.first { $0.id == albumId }
    }

    private var filteredEpisodes: [Track] {
        guard let album else { return [] }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return album.episodes }
        return album.episodes.filter {
            $0.title.lowercased().contains(q) || $0.intro.lowercased().contains(q)
        }
    }

    private var resumePosition: PlayPosition? {
        vm.localPositions[albumId]?.max(by: { $0.at < $1.at })
    }

    public var body: some View {
        Group {
            if let album {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        heroSection(album)
                            .padding(.horizontal, 16)
                            .padding(.top, 12)
                            .padding(.bottom, 20)

                        Divider().opacity(0.6)

                        episodesHeader(album)
                            .padding(.horizontal, 16)
                            .padding(.top, 16)
                            .padding(.bottom, 10)

                        if album.episodes.count > 8 {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                TextField("筛选剧集", text: $filterText)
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
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                        }

                        if filteredEpisodes.isEmpty {
                            Text(filterText.isEmpty ? "该订阅源暂未解析到可播放单集" : "没有匹配的单集")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else {
                            ForEach(Array(filteredEpisodes.enumerated()), id: \.element.id) { idx, track in
                                episodeRow(album: album, track: track, index: idx)
                                    .padding(.horizontal, 16)
                            }
                        }

                        PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
                    }
                }
                .background(palette.background.ignoresSafeArea())
                .refreshable {
                    if album.kind != .direct {
                        await vm.refreshCustomAlbum(album)
                    }
                }
                .navigationTitle(album.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if album.kind != .direct {
                                Button {
                                    Task { await vm.refreshCustomAlbum(album) }
                                } label: {
                                    Label("刷新订阅源", systemImage: "arrow.clockwise")
                                }
                            }
                            Button {
                                UIPasteboard.general.string = album.sourceUrl
                                vm.showToast("已复制源链接")
                            } label: {
                                Label("复制源链接", systemImage: "doc.on.doc")
                            }
                            Divider()
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label("从资料库移除", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 17))
                        }
                    }
                }
                .alert("从资料库移除", isPresented: $showDeleteConfirm) {
                    Button("取消", role: .cancel) {}
                    Button("移除", role: .destructive) {
                        vm.removeCustomAlbum(id: album.id)
                        dismiss()
                    }
                } message: {
                    Text("确定将《\(album.title)》从资料库中移除吗？（已下载的本地文件不会自动删除）")
                }
                .sheet(isPresented: $showFullIntro) {
                    NavigationStack {
                        ScrollView {
                            Text(album.intro)
                                .font(.body)
                                .foregroundStyle(palette.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                        .navigationTitle("节目简介")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("关闭") { showFullIntro = false }
                            }
                        }
                    }
                    .presentationDetents([.medium, .large])
                }
            } else {
                VStack(spacing: 12) {
                    Spacer()
                    Text("该节目已从资料库移除")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                    Button("返回") { dismiss() }
                        .buttonStyle(.bordered)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background.ignoresSafeArea())
            }
        }
    }

    private func heroSection(_ album: CustomPodcastAlbum) -> some View {
        VStack(spacing: 14) {
            CoverImage(urlString: album.coverUrl, size: 196, cornerRadius: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(palette.isDark ? 0.36 : 0.14), radius: 16, y: 8)

            VStack(spacing: 5) {
                Text(album.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                HStack(spacing: 6) {
                    Text(album.kind == .rss ? "RSS 订阅" : "URL 音频")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.onPrimaryContainer)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(palette.primaryContainer))

                    if !album.author.isEmpty {
                        Text(album.author)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primary)
                            .lineLimit(1)
                    }
                }

                let updatedStr = Formatters.shortDate(album.updatedAtMs)
                Text("共 \(album.episodes.count) 集" + (updatedStr.isEmpty ? "" : " · 更新于 \(updatedStr)"))
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }

            HStack(spacing: 10) {
                Button {
                    if let resume = resumePosition,
                       let match = album.episodes.first(where: { $0.id == resume.track.id }) {
                        vm.playCustomAlbum(album, startingAt: match, resumePositionMs: Int64(resume.positionSeconds * 1000))
                    } else if let first = album.episodes.first {
                        vm.playCustomAlbum(album, startingAt: first)
                    }
                } label: {
                    Label(resumePosition != nil ? "继续播放" : "播放最新单集", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule(style: .continuous).fill(palette.primary))
                }
                .buttonStyle(PressableButtonStyle(scale: 0.97))
                .disabled(album.episodes.isEmpty)

                if album.kind != .direct {
                    Button {
                        Task { await vm.refreshCustomAlbum(album) }
                    } label: {
                        Group {
                            if vm.customAlbumRefreshingId == album.id {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                        }
                        .foregroundStyle(palette.primary)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(palette.primaryContainer))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.92))
                }
            }

            if !album.intro.isEmpty {
                Text(album.intro)
                    .font(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onTapGesture { showFullIntro = true }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func episodesHeader(_ album: CustomPodcastAlbum) -> some View {
        HStack {
            Text("单集")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            Text("\(album.episodes.count) 集")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func episodeRow(album: CustomPodcastAlbum, track: Track, index: Int) -> some View {
        let isCurrent = vm.playingTrack?.id == track.id
        let dlTask = vm.downloadTask(for: track.id)

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(isCurrent ? palette.primary : palette.textPrimary)
                            .lineLimit(2)

                        if !track.intro.isEmpty {
                            Text(track.intro)
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 8)

                    Button {
                        if dlTask == nil {
                            vm.downloadTracks([track])
                        }
                    } label: {
                        Image(systemName: dlTask?.state == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(dlTask?.state == .done ? palette.primary : palette.textSecondary.opacity(0.75))
                            .frame(width: 30, height: 30)
                    }
                    .disabled(dlTask != nil)
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    Button {
                        if isCurrent {
                            vm.togglePlayback()
                        } else {
                            vm.playCustomAlbum(album, startingAt: track)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: (isCurrent && vm.progress.isPlaying) ? "pause.fill" : "play.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(track.duration > 0 ? Formatters.durationSeconds(track.duration) : "播放")
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                        .foregroundStyle(palette.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(palette.primaryContainer))
                    }
                    .buttonStyle(PressableButtonStyle(scale: 0.94))

                    if dlTask?.state == .done {
                        DownloadBadge()
                    } else if dlTask?.state == .running || dlTask?.state == .queued {
                        Text("下载中")
                            .font(.caption2)
                            .foregroundStyle(palette.primary)
                    }

                    Spacer()
                }
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .onTapGesture {
                if isCurrent {
                    vm.togglePlayback()
                } else {
                    vm.playCustomAlbum(album, startingAt: track)
                }
            }

            Divider().opacity(0.55)
        }
    }
}

// MARK: - Library Sub-Pages (节目 / 已保存 / 最新单集)

public struct LibraryShowsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !vm.customAlbums.isEmpty {
                    Text("自定义 URL / RSS 节目")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)

                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(vm.customAlbums) { album in
                            Button {
                                vm.openCustomAlbum(id: album.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    SquareCoverImage(urlString: album.coverUrl, maxPixel: 360, cornerRadius: 12)
                                    Text(album.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text("共 \(album.episodeCount) 集")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.97))
                        }
                    }
                }

                if !vm.subscriptions.isEmpty {
                    Text("喜马拉雅订阅节目")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)

                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(vm.subscriptions) { sub in
                            Button {
                                vm.openAlbum(albumId: sub.album.id, seed: sub.album)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    SquareCoverImage(urlString: sub.album.coverUrl, maxPixel: 360, cornerRadius: 12)
                                    Text(sub.album.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(sub.latestTitle.isEmpty ? sub.album.artist : sub.latestTitle)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(PressableButtonStyle(scale: 0.97))
                        }
                    }
                }

                if vm.customAlbums.isEmpty && vm.subscriptions.isEmpty {
                    Text("还没有关注或添加任何节目，点击右上角「+」即可通过 URL / RSS 导入。")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("节目")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    vm.addUrlSheetOpen = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

public struct LibrarySavedView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !vm.bookmarks.isEmpty {
                    Text("声音书签")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)

                    ForEach(vm.bookmarks) { bm in
                        HStack(spacing: 12) {
                            CoverImage(urlString: bm.track.coverUrl, size: 54, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(bm.track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(Formatters.durationMs(bm.positionMs))
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(palette.onPrimaryContainer)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(palette.primaryContainer))
                                    Text(bm.track.album)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Button {
                                vm.playInAlbum(bm.track, resumePositionMs: bm.positionMs)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(palette.primary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 6)
                        Divider().opacity(0.55)
                    }
                }

                if !vm.favorites.isEmpty {
                    Text("收藏的声音")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.top, vm.bookmarks.isEmpty ? 0 : 8)

                    ForEach(vm.favorites) { track in
                        HStack(spacing: 12) {
                            CoverImage(urlString: track.coverUrl, size: 54, cornerRadius: 10)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(2)
                                Text(track.album)
                                    .font(.caption)
                                    .foregroundStyle(palette.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                vm.playInAlbum(track)
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(palette.primary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 6)
                        Divider().opacity(0.55)
                    }
                }

                if vm.bookmarks.isEmpty && vm.favorites.isEmpty {
                    Text("暂无已保存的书签或收藏声音。")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("已保存")
        .navigationBarTitleDisplayMode(.large)
    }
}

public struct LibraryLatestView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    private struct LatestEntry: Identifiable {
        let id: String
        let track: Track
        let customAlbum: CustomPodcastAlbum?
        let subtitle: String
    }

    private var entries: [LatestEntry] {
        var result: [LatestEntry] = []
        for album in vm.customAlbums {
            for ep in album.episodes.prefix(8) {
                result.append(LatestEntry(
                    id: "rss:\(ep.id)",
                    track: ep,
                    customAlbum: album,
                    subtitle: "\(album.title) · RSS"
                ))
            }
        }
        for upd in vm.updates {
            let dateStr = Formatters.shortDate(upd.publishedAt)
            result.append(LatestEntry(
                id: "upd:\(upd.track.id)",
                track: upd.track,
                customAlbum: nil,
                subtitle: dateStr.isEmpty ? upd.track.album : "\(upd.track.album) · \(dateStr)"
            ))
        }
        return result
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if entries.isEmpty {
                    Text("暂无最新单集，订阅专辑或添加 RSS 后会自动汇总在这里。")
                        .font(.subheadline)
                        .foregroundStyle(palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                } else {
                    ForEach(entries) { entry in
                        let isPlayingThis = vm.playingTrack?.id == entry.track.id
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                CoverImage(urlString: entry.track.coverUrl, size: 54, cornerRadius: 10)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(isPlayingThis ? palette.primary : palette.textPrimary)
                                        .lineLimit(2)
                                    Text(entry.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Button {
                                    if isPlayingThis {
                                        vm.togglePlayback()
                                    } else if let customAlbum = entry.customAlbum {
                                        vm.playCustomAlbum(customAlbum, startingAt: entry.track)
                                    } else {
                                        vm.playUpdates(startingAt: entry.track)
                                    }
                                } label: {
                                    Image(systemName: (isPlayingThis && vm.progress.isPlaying) ? "pause.circle.fill" : "play.circle.fill")
                                        .font(.system(size: 26))
                                        .foregroundStyle(palette.primary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let customAlbum = entry.customAlbum {
                                    vm.openCustomAlbum(id: customAlbum.id)
                                } else if !entry.track.albumKey.isEmpty {
                                    let seed = try? Album(
                                        rawId: entry.track.albumKey,
                                        title: entry.track.album,
                                        artist: entry.track.artist,
                                        coverUrl: entry.track.coverUrl
                                    )
                                    vm.openAlbum(albumId: entry.track.albumKey, seed: seed)
                                }
                            }
                            Divider().padding(.leading, 66).opacity(0.55)
                        }
                    }
                }
                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("最新单集")
        .navigationBarTitleDisplayMode(.large)
    }
}
