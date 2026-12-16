import Combine
import Darwin
import Foundation
import SwiftUI
import UIKit

public struct CollectionRouteSpec: Hashable {
    public enum Mode: String, Hashable {
        /// 榜单样式：2 列封面 + 1、2、3、4 名次编号，右上角提供「所有类别 ⌄」切换
        case chart
        /// Apple 播客分类落地页：全出血彩色渐变横幅 + 热门节目排行横向轮播 + 更多<分类>内容声波子卡 + 精选/最新上架轮播
        case categoryHub
        /// 2 列平面精选网格列表（用于「精选 ›」「最新上架 ›」「子分类」及首页探索合集）
        case grid
    }

    public let title: String
    public let subtitle: String?
    public let mode: Mode
    public let categoryId: Int
    public let subcategory: String?
    public let sort: Int
    public let includeHomeRanking: Bool
    public let highScoreFirst: Bool
    public let themePrimaryArgb: UInt32?
    public let themeSecondaryArgb: UInt32?
    public let themeIcon: String?

    public init(
        title: String,
        subtitle: String? = nil,
        mode: Mode,
        categoryId: Int,
        subcategory: String? = nil,
        sort: Int = 1,
        includeHomeRanking: Bool = false,
        highScoreFirst: Bool = false,
        themePrimaryArgb: UInt32? = nil,
        themeSecondaryArgb: UInt32? = nil,
        themeIcon: String? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.mode = mode
        self.categoryId = categoryId
        self.subcategory = subcategory
        self.sort = sort
        self.includeHomeRanking = includeHomeRanking
        self.highScoreFirst = highScoreFirst
        self.themePrimaryArgb = themePrimaryArgb
        self.themeSecondaryArgb = themeSecondaryArgb
        self.themeIcon = themeIcon
    }

    public var favoriteKey: String {
        "\(categoryId):\(subcategory ?? "all")"
    }

    public static let hotChart = CollectionRouteSpec(
        title: "热播总榜",
        subtitle: "喜马拉雅热门节目排行",
        mode: .chart,
        categoryId: 3,
        subcategory: nil,
        sort: 1,
        includeHomeRanking: true
    )

    public static let risingChart = CollectionRouteSpec(
        title: "新书飙升榜",
        subtitle: "近期热门新上架节目",
        mode: .chart,
        categoryId: 3,
        subcategory: nil,
        sort: 2
    )

    public static let highScoreChart = CollectionRouteSpec(
        title: "高分口碑榜",
        subtitle: "高评分口碑精选节目",
        mode: .chart,
        categoryId: 3,
        subcategory: nil,
        sort: 1,
        highScoreFirst: true
    )

    public static let newBooks = CollectionRouteSpec(
        title: "热门新书",
        subtitle: "近期高热上架好书",
        mode: .grid,
        categoryId: 3,
        subcategory: nil,
        sort: 2
    )

    public static let exploreMore = CollectionRouteSpec(
        title: "探索更多内容",
        subtitle: "精选高分有声好书",
        mode: .grid,
        categoryId: 3,
        subcategory: nil,
        sort: 1,
        includeHomeRanking: true
    )

    public static let youMightLike = CollectionRouteSpec(
        title: "你可能还喜欢",
        subtitle: "基于热度与口碑精选",
        mode: .grid,
        categoryId: 3,
        subcategory: nil,
        sort: 0
    )
}

public enum AppRoute: Hashable {
    case album(id: String, seed: Album?)
    case customAlbum(id: String)
    case collection(CollectionRouteSpec)
    case user(uid: String)
}

public enum MainDestination: Int, CaseIterable, Identifiable {
    case home = 0
    case listening = 1
    case library = 2
    case search = 3

    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .home: return "主页"
        case .listening: return "听书"
        case .library: return "资料库"
        case .search: return "搜索"
        }
    }
    public var icon: String {
        switch self {
        case .home: return "house"
        case .listening: return "square.grid.2x2"
        case .library: return "rectangle.stack"
        case .search: return "magnifyingglass"
        }
    }
    public var activeIcon: String {
        switch self {
        case .home: return "house.fill"
        case .listening: return "square.grid.2x2.fill"
        case .library: return "rectangle.stack.fill"
        case .search: return "magnifyingglass"
        }
    }
}

public enum QueueLoopMode: String, CaseIterable {
    case sequential
    case repeatOne

    public var label: String {
        switch self {
        case .sequential: return "顺序播放"
        case .repeatOne: return "单曲循环"
        }
    }

    public var icon: String {
        switch self {
        case .sequential: return "text.line.first.and.arrowtriangle.forward"
        case .repeatOne: return "repeat.1"
        }
    }
}

public enum ListeningTabKey: String, CaseIterable, Identifiable {
    case subscriptions = "subscriptions"
    case history = "history"
    case favorites = "favorites"
    case bookmarks = "bookmarks"

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .subscriptions: return "订阅更新"
        case .history: return "历史"
        case .favorites: return "收藏"
        case .bookmarks: return "书签"
        }
    }

    public static func normalize(_ raw: [String]) -> [ListeningTabKey] {
        var kept: [ListeningTabKey] = []
        for item in raw {
            let mapped = (item == "updates") ? "subscriptions" : item
            if let key = ListeningTabKey(rawValue: mapped), !kept.contains(key) {
                kept.append(key)
            }
        }
        for key in allCases where !kept.contains(key) {
            kept.append(key)
        }
        return kept
    }
}

public struct DanmakuEntry: Identifiable, Equatable {
    public let id: String
    public let text: String
    public let highlighted: Bool
}

public struct HomeEditorialShelf: Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let categoryId: Int
    public let subcategory: String?
    public let sort: Int
    public let albums: [Album]
    public let stats: [String: HomeAlbumStats]
}

@MainActor
public final class PlaybackProgressStore: ObservableObject {
    @Published public var isPlaying: Bool = false
    @Published public var positionMs: Int64 = 0
    @Published public var durationMs: Int64 = 0
    @Published public var sleepRemainingSeconds: Int = 0
}

@MainActor
public final class MainViewModel: ObservableObject {
    public let container: AppContainer
    public let player: AudioPlayerService
    public let loginService: XmlyLogin
    public let progress = PlaybackProgressStore()

    // MARK: - Navigation & Toast
    @Published public var destination: MainDestination = .home
    @Published public var homePath: [AppRoute] = []
    @Published public var listeningPath: [AppRoute] = []
    @Published public var libraryPath: [AppRoute] = []
    @Published public var searchPath: [AppRoute] = []
    @Published public var accountSheetOpen: Bool = false
    @Published public var addUrlSheetOpen: Bool = false
    @Published public var playerOpen: Bool = false
    @Published public var toastMessage: String?
    private var toastTask: Task<Void, Never>?

    // MARK: - Library Custom RSS / URL Albums
    @Published public var customAlbums: [CustomPodcastAlbum] = []
    @Published public var customAlbumImporting: Bool = false
    @Published public var customAlbumRefreshingId: String?
    @Published public var favoriteCategoryKeys: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: "xmpro.favoriteCategoryKeys") ?? []
    )

    // MARK: - Appearance
    @Published public var themeMode: String = "system"
    @Published public var oledBlack: Bool = false
    @Published public var seedColor: UInt32 = ThemePreset.defaultArgb

    // MARK: - Accounts & Quota
    @Published public var accounts: [AccountSummary] = []
    @Published public var signedIn: Bool = false
    @Published public var autoClaim: Bool = true
    @Published public var quotaBusy: Bool = false
    @Published public var rewardTiers: [RewardTier] = []
    @Published public var rewardDiagnostics: String = ""

    // MARK: - Home & Channels & Discovery
    @Published public var channels: [HomeChannel] = []
    @Published public var hiddenChannels: [HomeChannel] = []
    private var allRawChannels: [HomeChannel] = []
    @Published public var selectedChannelId: Int?
    @Published public var tabs: [HomeTab] = []
    @Published public var selectedTabId: Int?
    @Published public var sections: [HomeSection] = []
    @Published public var homeLoading: Bool = false
    @Published public var homeError: String?

    @Published public var allCategories: [HomeCategoryGroup] = []
    @Published public var selectedCategoryId: Int = 3
    @Published public var selectedSubcategory: String?
    @Published public var categorySort: Int = 1
    @Published public var categoryAlbums: [Album] = []
    @Published public var categoryStats: [String: HomeAlbumStats] = [:]
    @Published public var categoryHasMore: Bool = false
    @Published public var categoryLoading: Bool = false
    private var categoryPage: Int = 1
    private var categorySeq: Int = 0

    @Published public var novelSubcategory: String?
    @Published public var novelSort: Int = 1
    @Published public var novelAlbums: [Album] = []
    @Published public var novelStats: [String: HomeAlbumStats] = [:]
    @Published public var novelHasMore: Bool = false
    @Published public var novelLoading: Bool = false
    private var novelPage: Int = 1
    private var novelSeq: Int = 0

    // MARK: - Home Editorial Storefront Shelves
    @Published public var homeNewBooks: [Album] = []
    @Published public var homeNewBooksStats: [String: HomeAlbumStats] = [:]
    @Published public var homeGenreShelves: [HomeEditorialShelf] = []
    @Published public var homeCrosstalkAlbums: [Album] = []
    @Published public var homeCrosstalkStats: [String: HomeAlbumStats] = [:]
    private var editorialLoadedOnce: Bool = false
    private var editorialTask: Task<Void, Never>?

    // MARK: - Search
    @Published public var searchQuery: String = ""
    @Published public var searchActive: Bool = false
    @Published public var searchKind: String = "album"
    @Published public var searchAlbums: [Album] = []
    @Published public var searchTracks: [Track] = []
    @Published public var searchLoading: Bool = false
    @Published public var searchHasMore: Bool = false
    @Published public var searchError: String?
    private var searchPage: Int = 1

    // MARK: - Album Detail
    @Published public var openAlbumId: String?
    @Published public var albumInfo: Album?
    @Published public var albumTracks: [Track] = []
    @Published public var albumTotal: Int = 0
    @Published public var albumLoading: Bool = false
    @Published public var albumError: String?
    @Published public var albumResume: HistoryRecord?
    @Published public var albumRangeStart: Int = 1
    @Published public var albumRangeEnd: Int = 100
    private var loadedAlbumPages: Set<Int> = []

    // MARK: - Listening Library
    @Published public var listeningTabOrder: [ListeningTabKey] = ListeningTabKey.allCases
    @Published public var updates: [UpdateItem] = []
    @Published public var updatesHasMore: Bool = false
    private var updatesNextTimeline: Int64?

    @Published public var subscriptions: [SubscriptionItem] = []
    @Published public var subscriptionsHasMore: Bool = false
    @Published public var subscriptionTotals: [String: Int] = [:]
    private var subscriptionsPage: Int = 1

    @Published public var history: [HistoryRecord] = []
    @Published public var localPositions: [String: [PlayPosition]] = [:]

    @Published public var favorites: [Track] = []
    @Published public var favoritesHasMore: Bool = false
    private var favoritesPage: Int = 1

    @Published public var bookmarks: [Bookmark] = []
    @Published public var listeningLoading: Bool = false

    // MARK: - Social & Anchor User Page
    @Published public var openUserUid: String?
    @Published public var userPage: UserPage?
    @Published public var userLoading: Bool = false
    @Published public var socialSheetKind: String? // "following" | "fans" | "subscriptions" | "favorites"
    @Published public var socialUsers: [SocialUser] = []
    @Published public var socialLoading: Bool = false

    // MARK: - Downloads
    @Published public var downloads: [DownloadTaskItem] = []

    // MARK: - Playback State
    @Published public var playingTrack: Track?
    @Published public var playingQuality: String = ""
    @Published public var playingSourceProvider: AudioSourceProvider = .ximalaya
    @Published public var sourceStrategy: PlaybackSourceStrategy = .auto
    @Published public var sourceHealth: SourceHealthSnapshot = SourceHealthSnapshot(
        ximalayaHealthy: true,
        ximalayaCooldownRemainingSec: 0,
        tingyouHealthy: true,
        tingyouCooldownRemainingSec: 0,
        lastSwitchReason: nil
    )
    @Published public var queueAll: [Track] = []
    @Published public var queueIndex: Int = 0
    @Published public var queueRangeStart: Int = 1
    @Published public var queueRangeEnd: Int = 100
    @Published public var queueAlbumTotal: Int = 0
    @Published public var queueLoadingMore: Bool = false
    @Published public var queueLoadingPrevious: Bool = false
    @Published public var queueReversed: Bool = false
    @Published public var queueLoopMode: QueueLoopMode = .sequential
    @Published public var playbackResolving: Bool = false

    @Published public var qualitySetting: String = "auto"
    @Published public var effectPreset: EffectPreset = .off
    @Published public var effectStrength: Int = 50
    @Published public var playSpeed: Float = 1.0
    @Published public var playVolume: Float = 1.0
    @Published public var skipTrimEnabled: Bool = false
    @Published public var skipTrimMode: String = "smart"
    @Published public var introSkipSeconds: Int = 15
    @Published public var outroSkipSeconds: Int = 15
    @Published public var officialSkipSegment: AlbumSkipSegment?
    @Published public var danmakuEnabled: Bool = true
    @Published public var danmakuEntries: [DanmakuEntry] = []
    @Published public var preloadNextEnabled: Bool = true
    @Published public var forcePlaybackEnabled: Bool = false

    // Sleep timer
    @Published public var sleepDeadline: Date?
    @Published public var sleepRemainingTracks: Int = 0
    @Published public var sleepSelectedMinutes: Int = 0
    public var sleepAtTrackEnd: Bool { sleepRemainingTracks > 0 }

    // Comments
    @Published public var commentsOpen: Bool = false
    @Published public var comments: [Comment] = []
    @Published public var commentsTotal: Int = 0
    @Published public var commentsHasMore: Bool = false
    @Published public var commentsLoading: Bool = false
    @Published public var commentsError: String?
    private var commentsPage: Int = 1
    private var commentsTrackNumber: String = ""
    private var commentsGeneration: Int = 0
    private var channelSeq: Int = 0
    private var loadingMoreSubscriptions: Bool = false
    private var loadingMoreUpdates: Bool = false
    private var loadingMoreFavorites: Bool = false
    private var backgroundedAt: Date?
    private var danmakuCache: [String: [DanmakuEntry]] = [:]
    private var queueAlbumId: String = ""
    private var queueGeneration = 0
    private var playbackTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var pendingTrackId: String?
    private var isInBackground: Bool = false

    private var playSeq: Int = 0
    private var trackStartedAtMs: Int64 = 0
    private var lastSyncAt: Date = .distantPast
    private var recoveryCount: Int = 0
    private var outroSkippedTrackId: String?
    private var playingRequiresReward: Bool = false
    private var playingRewardAccountIdentity: String?
    private var playingMetadataDurationSec: Double = 0
    private var pendingVipDebitSeconds: Double = 0
    private var suspectedVoiceRiskControl: Bool = false
    private var currentTrackFailedProviders: Set<AudioSourceProvider> = []
    private var lastRequestedResumeMs: Int64 = 0
    private var lastFailoverToastProvider: AudioSourceProvider?
    private var lastFailoverToastAt: Date = .distantPast
    private var finishingTrackId: String?
    private var cancellables: Set<AnyCancellable> = []
    private var tickerTask: Task<Void, Never>?
    private var autoClaimTask: Task<Void, Never>?
    private var claimPass: Task<Void, Never>?
    private var lastClaimCheck: Date?
    private var claimAccount: String?
    private var claimRequested = false
    private var lastObservedBeijingDay: String = XmlyRewards.beijingDayKey(ms: ServerClock.shared.now())
    private var midnightTickCounter: Int = 0
    private var lastForegroundHistorySyncAt: Date = .distantPast
    private struct PrefetchedTrack {
        let trackId: String
        let resolved: ResolvedAudio
        let strategy: PlaybackSourceStrategy
        let quality: String
        let accountIdentity: String?
        let createdAt: Date
    }

    private var prefetchedNext: PrefetchedTrack?
    private var preloadTask: Task<PrefetchedTrack?, Never>?
    private var preloadingTrackId: String?
    private var preloadFailedTrackIds: Set<String> = []
    private var memoryWarningObserver: NSObjectProtocol?
    private var searchGeneration = 0
    private var queueExpandTask: Task<Void, Never>?

    public static let novelPreferredSubcategories = [
        "言情", "悬疑", "都市", "幻想", "武侠", "历史", "男生最爱", "女生最爱",
        "仙侠幻想", "都市重生", "悬疑推理", "历史纵横", "古风言情", "宫闱宅斗",
        "三体科幻", "出版小说", "热门小说", "免费精选",
    ]

    public init() {
        self.container = AppContainer()
        self.player = AudioPlayerService()
        self.loginService = XmlyLogin(deviceOverride: container.deviceId)

        loadSettingsFromContainer()
        bindPlayerAndDownloads()
        restoreSession()
        startTicker()
        startAutoClaimLoop()
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.invalidatePreload()
            }
        }

        Task {
            await loadHome()
            if signedIn {
                await refreshListening()
                await syncProfiles(manual: false)
            }
        }
    }

    deinit {
        tickerTask?.cancel()
        autoClaimTask?.cancel()
        claimPass?.cancel()
        queueExpandTask?.cancel()
        playbackTask?.cancel()
        recoveryTask?.cancel()
        preloadTask?.cancel()
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
    }

    public var currentAccount: AccountSummary? {
        accounts.first(where: { $0.active }) ?? accounts.first
    }

    public var subscribedAlbumIds: Set<String> {
        Set(subscriptions.map { $0.album.id })
    }

    public var favoriteTrackIds: Set<String> {
        Set(favorites.map { $0.id })
    }

    public var playingTitle: String? {
        playingTrack?.title
    }

    public var isPlayingTrackFavorited: Bool {
        guard let t = playingTrack else { return false }
        return favoriteTrackIds.contains(t.id)
    }

    public var visibleQueue: [Track] {
        guard !queueAll.isEmpty else { return [] }
        let start = max(0, queueRangeStart - 1)
        let end = min(queueAll.count - 1, max(start, queueRangeEnd - 1))
        if start >= queueAll.count { return queueAll }
        return Array(queueAll[start...end])
    }

    public var queueDisplayTotal: Int {
        max(queueAlbumTotal, queueAll.count)
    }

    public var currentEpisodeDisplayNumber: Int {
        if let t = playingTrack {
            if queueAll.indices.contains(queueIndex), queueAll[queueIndex].id == t.id,
               let position = queueAll[queueIndex].officialPosition { return position }
            return t.officialPosition ?? t.orderNo ?? (queueIndex + 1)
        }
        return queueIndex + 1
    }

    private var queueTotalPages: Int {
        guard queueAlbumTotal > 0 else { return 0 }
        return (queueAlbumTotal - 1) / XmlyIdentifiers.albumPageSize + 1
    }

    private var firstLoadedOfficialPosition: Int {
        queueAll.first?.officialPosition ?? queueAll.first?.orderNo ?? 1
    }

    private var lastLoadedOfficialPosition: Int {
        queueAll.last?.officialPosition ?? queueAll.last?.orderNo ?? queueAll.count
    }

    public var hasPreviousAlbumQueuePages: Bool {
        guard !queueAlbumId.isEmpty else { return false }
        return firstLoadedOfficialPosition > 1
    }

    public var hasMoreAlbumQueuePages: Bool {
        guard !queueAlbumId.isEmpty, !queueAlbumId.hasPrefix("rss:") else { return false }
        if queueAlbumTotal <= 0 { return true }
        return lastLoadedOfficialPosition < queueAlbumTotal
    }

    public var hasPreviousQueueItems: Bool {
        queueRangeStart > 1 || hasPreviousAlbumQueuePages
    }

    public var hasMoreQueueItems: Bool {
        queueRangeEnd < queueAll.count || hasMoreAlbumQueuePages
    }

    // MARK: - Init & Binding

    private func loadSettingsFromContainer() {
        themeMode = container.themeMode()
        oledBlack = container.oledBlack()
        seedColor = container.seedColor()
        autoClaim = container.autoClaim()
        qualitySetting = container.playbackQuality()
        effectPreset = EffectPreset.of(container.effectPreset())
        effectStrength = container.effectStrength()
        playSpeed = container.playSpeed()
        playVolume = container.playVolume()
        skipTrimEnabled = container.skipTrimEnabled()
        skipTrimMode = container.skipTrimMode()
        introSkipSeconds = container.introSkipSeconds()
        outroSkipSeconds = container.outroSkipSeconds()
        danmakuEnabled = container.danmakuEnabled()
        sourceStrategy = container.sourceStrategy()
        preloadNextEnabled = container.preloadNextEnabled()
        forcePlaybackEnabled = container.forcePlaybackEnabled()
        listeningTabOrder = ListeningTabKey.normalize(container.listeningTabOrder())
        player.setSpeed(playSpeed)
        player.setVolume(playVolume)
        player.setForcePlayback(forcePlaybackEnabled)
        refreshAccounts()
        refreshBookmarks()
        refreshLocalPositions()
        refreshCustomAlbums()
        refreshSourceHealth()
    }

    private func bindPlayerAndDownloads() {
        player.$isPlaying.sink { [weak self] val in
            guard let self, self.progress.isPlaying != val else { return }
            self.progress.isPlaying = val
        }.store(in: &cancellables)

        player.$positionMs.sink { [weak self] val in
            guard let self, self.progress.positionMs != val else { return }
            self.progress.positionMs = val
        }.store(in: &cancellables)

        player.$durationMs.sink { [weak self] val in
            guard let self, val > 0, self.progress.durationMs != val else { return }
            self.progress.durationMs = val
        }.store(in: &cancellables)

        player.$lastError.compactMap { $0 }.sink { [weak self] err in
            guard let self else { return }
            self.handlePlaybackFailure(message: err.message, atMs: err.positionMs)
        }.store(in: &cancellables)

        player.onTrackEnded = { [weak self] endedId in
            self?.handleTrackEnded(mediaId: endedId)
        }
        player.onActualDurationObserved = { [weak self] mediaId, actualMs in
            guard let self, self.playingTrack?.id == mediaId,
                  self.playingSourceProvider == .ximalaya else { return }
            if XmlyRewards.isSuspectedVoiceRestriction(
                requiresReward: self.playingRequiresReward,
                metadataDurationSec: self.playingMetadataDurationSec,
                actualDurationMs: actualMs
            ) {
                self.suspectedVoiceRiskControl = true
                self.pendingVipDebitSeconds = 0
                if let id = self.playingRewardAccountIdentity, !id.isEmpty, id != XmlyClient.anonymous {
                    self.container.recordRateLimit(identity: id, retryAfter: 24 * 3600)
                    self.refreshAccounts()
                }
                self.container.sourceRouter.health.recordFailure(
                    .ximalaya,
                    immediateCooldownSeconds: 24 * 3600,
                    reason: "检测到官方限制提示音"
                )
                self.refreshSourceHealth()
                // 若启用多源容灾且本集尚未尝试听友源，立即原地无缝切源继续播放当前集
                if self.sourceStrategy != .ximalayaOnly,
                   !self.currentTrackFailedProviders.contains(.tingyou),
                   let track = self.playingTrack {
                    self.currentTrackFailedProviders.insert(.ximalaya)
                    let resumePos = max(0, self.lastRequestedResumeMs)
                    self.showToast("主源触发限制提示音，正在无缝切换至听友备用源…")
                    self.startTrack(
                        track,
                        resumePositionMs: resumePos,
                        resetRecovery: true,
                        preferredProvider: .tingyou,
                        excludedProviders: self.currentTrackFailedProviders
                    )
                }
            }
        }
        player.onRemoteNext = { [weak self] in
            Task { @MainActor in self?.nextTrack() }
        }
        player.onRemotePrevious = { [weak self] in
            Task { @MainActor in self?.previousTrack() }
        }
        player.onRemoteToggle = { [weak self] in
            Task { @MainActor in self?.togglePlayback() }
        }
        player.onUserPause = { [weak self] in
            guard let self else { return }
            self.cancelPlaybackRequest()
            self.flushVipListeningDebit(minSeconds: 15)
            self.syncProgress(force: true)
            self.saveCurrentSession()
        }

        container.downloads.$tasks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in
                self?.downloads = list
            }
            .store(in: &cancellables)
    }

    private func restoreSession() {
        guard let session = container.playSession() else { return }
        playingTrack = session.track
        queueAll = session.queue
        queueIndex = max(0, min(session.index, max(0, session.queue.count - 1)))
        progress.positionMs = session.positionMs
        progress.durationMs = Int64(max(0, session.track.duration) * 1000)
        playingQuality = session.quality
        if session.quality == "tingyou_aac" {
            playingSourceProvider = .tingyou
        } else if session.quality == "rss_audio" || session.track.isCustomStream {
            playingSourceProvider = .rss
        } else if session.quality == "本地文件" || container.downloads.hasLocal(trackId: session.track.id) {
            playingSourceProvider = .local
        } else {
            playingSourceProvider = .ximalaya
        }
        let orderedAlbum = session.isAlbumQueue && session.queue.allSatisfy {
            $0.albumKey == session.track.albumKey && ($0.officialPosition ?? $0.orderNo ?? 0) > 0
        }
        queueAlbumId = orderedAlbum ? session.track.albumKey : ""
        queueAlbumTotal = 0
        syncQueueRangeForIndex(queueIndex)

        if !queueAlbumId.isEmpty {
            let aid = queueAlbumId
            Task { [weak self] in
                await self?.refreshQueueAlbumMetadataIfNeeded(albumId: aid)
            }
        }
    }

    private func refreshQueueAlbumMetadataIfNeeded(albumId: String) async {
        guard !albumId.isEmpty, queueAlbumId == albumId else { return }
        guard let client = try? container.client(container.activeAccount) else { return }
        let generation = queueGeneration
        let total = await client.albumTrackCount(albumId: albumId)
        guard generation == queueGeneration, queueAlbumId == albumId else { return }
        if total > queueAlbumTotal {
            queueAlbumTotal = total
        }
        maybeFetchNextQueuePage()
    }

    public func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }

    public func onAppInactive() {
        flushVipListeningDebit(minSeconds: 15)
        syncProgress(force: true)
        saveCurrentSession()
        container.flushStorage()
    }

    public func onAppBackgrounded() {
        isInBackground = true
        backgroundedAt = Date()
        flushVipListeningDebit(minSeconds: 15)
        syncProgress(force: true)
        saveCurrentSession()
        container.flushStorage()

        // Aggressive memory trim for iOS background audio (Jetsam protection)
        player.setBackgroundMode(true)
        let bgDurSec = Double(max(0, progress.durationMs - (skipTrimEnabled ? effectiveOutroMs() : 0))) / 1000.0
        let bgPosSec = Double(max(0, progress.positionMs)) / 1000.0
        let bgRemainingSec = bgDurSec > 0 ? max(0, bgDurSec - bgPosSec) : .infinity
        if bgRemainingSec > PlaybackPreloadPolicy.backgroundWarmLeadSeconds + 10 {
            // 距本集结束还较远时，退后台立即释放预挂起的 AVPlayerItem 缓冲，临近结束时再自动轻量化预热
            invalidatePreload(keepResolvedCache: true)
        }
        container.sourceRouter.purgeCaches(keepingAlbumKey: playingTrack?.albumKey)
        container.clearAlbumMetadataCache(keepingAlbumKey: playingTrack?.albumKey)
        danmakuCache.removeAll()
        danmakuEntries = []
        if !commentsOpen {
            comments = []
            commentsTrackNumber = ""
        }
        if !searchActive {
            searchAlbums = []
            searchTracks = []
        }
        socialUsers = []
        if openUserUid == nil { userPage = nil }
        // Trim large browse feeds when backgrounded; reloads seamlessly if needed
        if categoryAlbums.count > 20 {
            categoryAlbums = Array(categoryAlbums.prefix(20))
            categoryPage = 1
            categoryHasMore = true
        }
        if novelAlbums.count > 20 {
            novelAlbums = Array(novelAlbums.prefix(20))
            novelPage = 1
            novelHasMore = true
        }
        ImageCache.shared.purgeDecodedBitmapsOnly()
        // Return freed heap pages back to the OS kernel immediately after SwiftUI tears down foreground views
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    public func onAppForegrounded() {
        let wasBackgrounded = isInBackground
        let awaySeconds = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
        isInBackground = false
        backgroundedAt = nil
        player.setBackgroundMode(false)
        if wasBackgrounded && awaySeconds >= 5 {
            container.resetConnections()
        }
        requestAutoClaim()
        if wasBackgrounded {
            ImageCache.shared.notifyForegroundRestore()
        }
        if let track = playingTrack, danmakuEnabled, danmakuEntries.isEmpty, playerOpen {
            prefetchDanmaku(trackNumber: track.number)
        }
        if wasBackgrounded && signedIn, Date().timeIntervalSince(lastForegroundHistorySyncAt) >= 30 {
            lastForegroundHistorySyncAt = Date()
            Task { await refreshHistory() }
        }
    }

    // MARK: - Ticker (Sleep Timer, Outro Skip, 60s Sync)

    private func startTicker() {
        tickerTask?.cancel()
        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { break }
                self.tick()
            }
        }
    }

    @discardableResult
    private func expireSleepTimerIfNeeded() -> Bool {
        guard let deadline = sleepDeadline, deadline <= Date() else { return false }
        clearSleepTimer()
        player.pause()
        showToast("定时关闭已到点，已暂停播放")
        return true
    }

    private func tick() {
        midnightTickCounter += 1
        if midnightTickCounter >= 15 {
            midnightTickCounter = 0
            checkBeijingMidnightRollover()
        }

        if expireSleepTimerIfNeeded() { return }
        // Sleep timer countdown
        if let deadline = sleepDeadline {
            let rem = Int(ceil(deadline.timeIntervalSinceNow))
            if progress.sleepRemainingSeconds != rem {
                progress.sleepRemainingSeconds = rem
            }
        } else if progress.sleepRemainingSeconds != 0 {
            progress.sleepRemainingSeconds = 0
        }

        guard progress.isPlaying, let track = playingTrack else { return }

        if playingRequiresReward && !playbackResolving && !suspectedVoiceRiskControl {
            pendingVipDebitSeconds += 1.0
            if pendingVipDebitSeconds >= 180 {
                flushVipListeningDebit(minSeconds: 180)
            }
        }

        // Outro skip check
        let durMs = progress.durationMs
        let posMs = progress.positionMs
        if !playbackResolving && skipTrimEnabled && durMs > 10_000 && outroSkippedTrackId != track.id {
            let outroMs = effectiveOutroMs()
            if outroMs > 0 {
                let threshold = max(2_000, durMs - outroMs)
                if posMs >= threshold {
                    outroSkippedTrackId = track.id
                    player.pauseForTransition()
                    player.beginBackgroundTransition()
                    handleTrackEnded(mediaId: track.id)
                    return
                }
            }
        }

        // 下一集智能预加载（本地/听友/免费源稳定后预热，喜马拉雅 VIP 仅临近播完 ≤ 35s 触发）
        maybePreloadNextTrack()

        // Periodic progress sync (every 60s)
        if Date().timeIntervalSince(lastSyncAt) >= 60 {
            syncProgress(force: false)
            saveCurrentSession()
        }
    }

    private func checkBeijingMidnightRollover() {
        let nowMs = ServerClock.shared.now()
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        guard today != lastObservedBeijingDay else { return }
        guard XmlyRewards.secondsPastBeijingMidnight(ms: nowMs) >= XmlyRewards.midnightJitterSeconds else { return }
        lastObservedBeijingDay = today
        lastClaimCheck = nil
        XmlyClient.invalidateQuotaCache()
        refreshAccounts()
        requestAutoClaim(force: false)
    }

    private func startAutoClaimLoop() {
        autoClaimTask?.cancel()
        let pastMidnight = XmlyRewards.secondsPastBeijingMidnight(ms: ServerClock.shared.now())
        if pastMidnight >= XmlyRewards.midnightJitterSeconds {
            requestAutoClaim()
        }
        autoClaimTask = Task { [weak self] in
            if pastMidnight < XmlyRewards.midnightJitterSeconds {
                let waitSec = UInt64(max(1, XmlyRewards.midnightJitterSeconds - pastMidnight))
                try? await Task.sleep(nanoseconds: waitSec * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.requestAutoClaim()
            }
            while !Task.isCancelled {
                // 仅作低频兜底（30 分钟），当日已核验且余额充足或已达上限时不会发出任何网络请求
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                self.checkBeijingMidnightRollover()
                self.requestAutoClaim()
            }
        }
    }

    private func requestAutoClaim(force: Bool = false) {
        guard autoClaim, let identity = container.activeAccount,
              let account = accounts.first(where: { $0.identity == identity }), !account.paused else { return }
        let nowMs = ServerClock.shared.now()
        let today = XmlyRewards.beijingDayKey(ms: nowMs)
        if today != lastObservedBeijingDay {
            lastObservedBeijingDay = today
            lastClaimCheck = nil
            XmlyClient.invalidateQuotaCache(for: identity)
        }
        guard container.shouldRunAutoClaim(identity: identity, nowMs: nowMs, forceSameDay: force) else { return }
        if claimPass != nil {
            if force || claimAccount != identity { claimRequested = true }
            return
        }
        if !force, claimAccount == identity, let lastClaimCheck, Date().timeIntervalSince(lastClaimCheck) < 60 { return }
        claimAccount = identity
        lastClaimCheck = Date()
        claimPass = Task { [weak self] in
            guard let self else { return }
            defer {
                self.claimPass = nil
                if self.claimRequested {
                    self.claimRequested = false
                    self.requestAutoClaim(force: true)
                }
            }
            guard !Task.isCancelled, self.autoClaim, self.container.activeAccount == identity else { return }
            do {
                _ = try await self.container.refreshRewards(identity: identity, forceSameDay: force)
            } catch let error as XmlyError {
                let shouldNotify = force || error.code == "rate_limited" || !error.definitive
                if self.container.activeAccount == identity && !self.isInBackground && !Task.isCancelled && shouldNotify {
                    self.showToast(error.localizedDescription)
                }
            } catch {
                if self.container.activeAccount == identity && !self.isInBackground && !Task.isCancelled {
                    self.showToast(error.localizedDescription)
                }
            }
            self.refreshAccounts()
        }
    }

    // MARK: - Home & Channels & Discovery

    public func loadHome() async {
        homeLoading = true
        homeError = nil
        do {
            let client = try container.client(container.activeAccount)
            let exp = XmlyExperience(client: client)
            async let channelsReq = exp.channels()
            async let catsReq = exp.categories()

            let fetchedChannels = try await channelsReq
            let fetchedCats = (try? await catsReq) ?? []
            allRawChannels = fetchedChannels
            applyChannelPreferences()
            if !fetchedCats.isEmpty {
                allCategories = fetchedCats
            }

            if selectedChannelId == nil || !channels.contains(where: { $0.pageId == selectedChannelId }) {
                selectedChannelId = channels.first?.pageId
            }
            if let cid = selectedChannelId {
                await selectChannel(pageId: cid, force: true)
            }
            if !allCategories.isEmpty && categoryAlbums.isEmpty {
                await loadCategoryAlbums(reset: true)
            }
            triggerEditorialShelvesLoad(force: !editorialLoadedOnce)
        } catch {
            homeError = error.localizedDescription
        }
        homeLoading = false
    }

    public func openSearchWithQuery(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        destination = .search
        popToRoot(for: .search)
        searchQuery = q
        performSearch(kind: "album")
    }

    public func triggerEditorialShelvesLoad(force: Bool = false) {
        if !force && editorialLoadedOnce && !homeGenreShelves.isEmpty { return }
        editorialTask?.cancel()
        editorialTask = Task { [weak self] in
            guard let self else { return }
            await self.loadEditorialShelves()
        }
    }

    private func loadEditorialShelves() async {
        guard let client = try? container.client(container.activeAccount) else { return }
        let exp = XmlyExperience(client: client)
        let flatCats = allCategories.flatMap { $0.categories }
        let audiobookSubs = Set(flatCats.first(where: { $0.id == 3 })?.subcategories.map { $0.name } ?? [])

        func pickSub(_ candidates: [String]) -> String? {
            for name in candidates where audiobookSubs.contains(name) {
                return name
            }
            return candidates.first
        }

        let crosstalkCatId = flatCats.first(where: { $0.name.contains("相声") || $0.name.contains("评书") })?.id ?? 12
        let historyCatId = flatCats.first(where: { $0.name.contains("历史") })?.id ?? 9

        let fantasySub = pickSub(["幻想", "仙侠幻想", "玄幻"])
        let wuxiaSub = pickSub(["武侠"])
        let suspenseSub = pickSub(["悬疑", "悬疑推理"])
        let urbanSub = pickSub(["都市", "都市重生"])
        let romanceSub = pickSub(["言情", "古风言情"])

        async let newBooksReq = try? exp.categoryAlbums(categoryId: 3, subcategory: nil, sort: 2, page: 1, pageSize: 12)
        async let fantasyReq = try? exp.categoryAlbums(categoryId: 3, subcategory: fantasySub, sort: 1, page: 1, pageSize: 10)
        async let wuxiaReq = try? exp.categoryAlbums(categoryId: 3, subcategory: wuxiaSub, sort: 1, page: 1, pageSize: 10)
        async let suspenseReq = try? exp.categoryAlbums(categoryId: 3, subcategory: suspenseSub, sort: 1, page: 1, pageSize: 10)
        async let urbanReq = try? exp.categoryAlbums(categoryId: 3, subcategory: urbanSub, sort: 1, page: 1, pageSize: 10)
        async let romanceReq = try? exp.categoryAlbums(categoryId: 3, subcategory: romanceSub, sort: 1, page: 1, pageSize: 10)
        async let historyReq = try? exp.categoryAlbums(categoryId: historyCatId, subcategory: nil, sort: 1, page: 1, pageSize: 10)
        async let crosstalkReq = try? exp.categoryAlbums(categoryId: crosstalkCatId, subcategory: nil, sort: 1, page: 1, pageSize: 10)

        let (newBooks, fantasy, wuxia, suspense, urban, romance, history, crosstalk) = await (
            newBooksReq, fantasyReq, wuxiaReq, suspenseReq, urbanReq, romanceReq, historyReq, crosstalkReq
        )
        guard !Task.isCancelled else { return }

        if let newBooks, !newBooks.albums.isEmpty {
            homeNewBooks = newBooks.albums
            homeNewBooksStats = newBooks.stats
        }
        if let crosstalk, !crosstalk.albums.isEmpty {
            homeCrosstalkAlbums = crosstalk.albums
            homeCrosstalkStats = crosstalk.stats
        }

        var shelves: [HomeEditorialShelf] = []
        if let fantasy, !fantasy.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "fantasy",
                title: "玄幻奇幻",
                subtitle: "东方玄幻与异世大作",
                categoryId: 3,
                subcategory: fantasySub,
                sort: 1,
                albums: fantasy.albums,
                stats: fantasy.stats
            ))
        }
        if let wuxia, !wuxia.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "wuxia",
                title: "武侠仙侠",
                subtitle: "江湖豪情与修仙经典",
                categoryId: 3,
                subcategory: wuxiaSub,
                sort: 1,
                albums: wuxia.albums,
                stats: wuxia.stats
            ))
        }
        if let suspense, !suspense.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "suspense",
                title: "悬疑推理",
                subtitle: "高能烧脑与惊悚探案",
                categoryId: 3,
                subcategory: suspenseSub,
                sort: 1,
                albums: suspense.albums,
                stats: suspense.stats
            ))
        }
        if let urban, !urban.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "urban",
                title: "都市现代",
                subtitle: "热血逆袭与职场人生",
                categoryId: 3,
                subcategory: urbanSub,
                sort: 1,
                albums: urban.albums,
                stats: urban.stats
            ))
        }
        if let history, !history.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "history",
                title: "历史人文",
                subtitle: "品读历史与文化经典",
                categoryId: historyCatId,
                subcategory: nil,
                sort: 1,
                albums: history.albums,
                stats: history.stats
            ))
        }
        if let romance, !romance.albums.isEmpty {
            shelves.append(HomeEditorialShelf(
                id: "romance",
                title: "言情古风",
                subtitle: "甜宠虐恋与权谋古韵",
                categoryId: 3,
                subcategory: romanceSub,
                sort: 1,
                albums: romance.albums,
                stats: romance.stats
            ))
        }
        if !shelves.isEmpty {
            homeGenreShelves = shelves
            editorialLoadedOnce = true
        }
    }

    private func applyChannelPreferences() {
        let (order, hiddenSet) = container.channelPreferences()
        var ordered: [HomeChannel] = []
        var hidden: [HomeChannel] = []
        let byId = Dictionary(uniqueKeysWithValues: allRawChannels.map { ($0.pageId, $0) })
        var placed: Set<Int> = []

        for id in order {
            guard let ch = byId[id] else { continue }
            placed.insert(id)
            if hiddenSet.contains(id) {
                hidden.append(ch)
            } else {
                ordered.append(ch)
            }
        }
        for ch in allRawChannels where !placed.contains(ch.pageId) {
            if hiddenSet.contains(ch.pageId) {
                hidden.append(ch)
            } else {
                ordered.append(ch)
            }
        }
        if ordered.isEmpty, let first = hidden.first {
            ordered = [first]
            hidden.removeFirst()
        }
        channels = ordered
        hiddenChannels = hidden
    }

    public func moveChannel(pageId: Int, delta: Int) {
        guard let idx = channels.firstIndex(where: { $0.pageId == pageId }) else { return }
        let target = idx + delta
        guard channels.indices.contains(target) else { return }
        channels.swapAt(idx, target)
        saveChannelPreferences()
    }

    public func hideChannel(pageId: Int) {
        guard channels.count > 1, let idx = channels.firstIndex(where: { $0.pageId == pageId }) else {
            showToast("至少保留 1 个频道")
            return
        }
        let ch = channels.remove(at: idx)
        hiddenChannels.append(ch)
        saveChannelPreferences()
        if selectedChannelId == pageId, let first = channels.first {
            Task { await selectChannel(pageId: first.pageId) }
        }
    }

    public func showChannel(pageId: Int) {
        guard let idx = hiddenChannels.firstIndex(where: { $0.pageId == pageId }) else { return }
        let ch = hiddenChannels.remove(at: idx)
        channels.append(ch)
        saveChannelPreferences()
    }

    public func resetChannels() {
        container.setChannelPreferences(order: [], hidden: [])
        applyChannelPreferences()
    }

    private func saveChannelPreferences() {
        let order = channels.map { $0.pageId } + hiddenChannels.map { $0.pageId }
        let hidden = Set(hiddenChannels.map { $0.pageId })
        container.setChannelPreferences(order: order, hidden: hidden)
    }

    public func selectChannel(pageId: Int, tabId: Int? = nil, force: Bool = false) async {
        if !force && selectedChannelId == pageId && selectedTabId == tabId && !sections.isEmpty {
            return
        }
        channelSeq += 1
        let seq = channelSeq
        selectedChannelId = pageId
        selectedTabId = tabId
        homeLoading = true
        homeError = nil
        do {
            let client = try container.client(container.activeAccount)
            let exp = XmlyExperience(client: client)
            var content = try await exp.home(pageId: pageId, tabId: tabId)
            guard seq == channelSeq else { return }
            if tabId == nil, let firstTab = content.tabs.first {
                selectedTabId = firstTab.tabId
                if let subContent = try? await exp.home(pageId: pageId, tabId: firstTab.tabId) {
                    guard seq == channelSeq else { return }
                    content = HomeContent(sections: subContent.sections, tabs: content.tabs)
                }
            }
            guard seq == channelSeq else { return }
            sections = content.sections
            if tabId == nil {
                tabs = content.tabs
            }
        } catch is CancellationError {
            return
        } catch {
            guard seq == channelSeq else { return }
            homeError = error.localizedDescription
        }
        if seq == channelSeq { homeLoading = false }
    }

    public func selectCategory(_ categoryId: Int) {
        selectedCategoryId = categoryId
        selectedSubcategory = nil
        Task { await loadCategoryAlbums(reset: true) }
    }

    public func selectSubcategory(_ name: String?) {
        selectedSubcategory = name
        Task { await loadCategoryAlbums(reset: true) }
    }

    public func selectCategorySort(_ sort: Int) {
        categorySort = sort
        Task { await loadCategoryAlbums(reset: true) }
    }

    public func loadMoreCategoryAlbums() {
        guard !categoryLoading, categoryHasMore else { return }
        Task { await loadCategoryAlbums(reset: false) }
    }

    private func loadCategoryAlbums(reset: Bool) async {
        categorySeq += 1
        let seq = categorySeq
        categoryLoading = true
        let page = reset ? 1 : (categoryPage + 1)
        do {
            let client = try container.client(container.activeAccount)
            let exp = XmlyExperience(client: client)
            let result = try await exp.categoryAlbums(
                categoryId: selectedCategoryId,
                subcategory: selectedSubcategory,
                sort: categorySort,
                page: page,
                pageSize: 20
            )
            guard seq == categorySeq else { return }
            if reset {
                categoryAlbums = result.albums
                categoryStats = result.stats
            } else {
                let existing = Set(categoryAlbums.map { $0.id })
                categoryAlbums.append(contentsOf: result.albums.filter { !existing.contains($0.id) })
                for (k, v) in result.stats { categoryStats[k] = v }
            }
            categoryPage = page
            categoryHasMore = result.hasMore
        } catch {
            if reset { showToast(error.localizedDescription) }
        }
        if seq == categorySeq { categoryLoading = false }
    }

    public var novelSubcategories: [HomeSubcategory] {
        let subs = allCategories.flatMap { $0.categories }.first(where: { $0.id == 3 })?.subcategories ?? []
        let orderMap = Dictionary(uniqueKeysWithValues: Self.novelPreferredSubcategories.enumerated().map { ($1, $0) })
        return subs.sorted { a, b in
            let ia = orderMap[a.name] ?? Int.max
            let ib = orderMap[b.name] ?? Int.max
            if ia != ib { return ia < ib }
            return a.id < b.id
        }
    }

    public func selectNovelSubcategory(_ name: String?) {
        novelSubcategory = name
        if name == nil {
            novelAlbums = []
            novelHasMore = false
        } else {
            Task { await loadNovelAlbums(reset: true) }
        }
    }

    public func selectNovelSort(_ sort: Int) {
        novelSort = sort
        if novelSubcategory != nil {
            Task { await loadNovelAlbums(reset: true) }
        }
    }

    public func loadMoreNovelAlbums() {
        guard !novelLoading, novelHasMore, novelSubcategory != nil else { return }
        Task { await loadNovelAlbums(reset: false) }
    }

    private func loadNovelAlbums(reset: Bool) async {
        guard let sub = novelSubcategory else { return }
        novelSeq += 1
        let seq = novelSeq
        novelLoading = true
        let page = reset ? 1 : (novelPage + 1)
        do {
            let client = try container.client(container.activeAccount)
            let exp = XmlyExperience(client: client)
            let result = try await exp.categoryAlbums(categoryId: 3, subcategory: sub, sort: novelSort, page: page, pageSize: 20)
            guard seq == novelSeq else { return }
            if reset {
                novelAlbums = result.albums
                novelStats = result.stats
            } else {
                let existing = Set(novelAlbums.map { $0.id })
                novelAlbums.append(contentsOf: result.albums.filter { !existing.contains($0.id) })
                for (k, v) in result.stats { novelStats[k] = v }
            }
            novelPage = page
            novelHasMore = result.hasMore
        } catch {
            if reset { showToast(error.localizedDescription) }
        }
        if seq == novelSeq { novelLoading = false }
    }

    // MARK: - Search

    public func performSearch(kind: String? = nil) {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            clearSearch()
            return
        }
        if let kind { searchKind = kind }
        searchActive = true
        Task { await runSearch(reset: true) }
    }

    public func searchMore() {
        guard !searchLoading, searchHasMore, searchActive else { return }
        Task { await runSearch(reset: false) }
    }

    public func clearSearch() {
        searchGeneration += 1
        searchLoading = false
        searchQuery = ""
        searchActive = false
        searchAlbums = []
        searchTracks = []
        searchError = nil
        searchHasMore = false
    }

    private func runSearch(reset: Bool) async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchGeneration += 1
        let generation = searchGeneration
        searchLoading = true
        searchError = nil
        let page = reset ? 1 : (searchPage + 1)
        do {
            let client = try container.client(container.activeAccount)
            let res = try await client.search(query: q, kind: searchKind, page: page, pageSize: 20)
            guard generation == searchGeneration else { return }
            if reset {
                searchAlbums = res.albums
                searchTracks = res.tracks
            } else {
                if searchKind == "album" {
                    let ids = Set(searchAlbums.map { $0.id })
                    searchAlbums.append(contentsOf: res.albums.filter { !ids.contains($0.id) })
                } else {
                    let ids = Set(searchTracks.map { $0.id })
                    searchTracks.append(contentsOf: res.tracks.filter { !ids.contains($0.id) })
                }
            }
            searchPage = page
            let count = (searchKind == "album") ? searchAlbums.count : searchTracks.count
            searchHasMore = count < res.total && !(searchKind == "album" ? res.albums.isEmpty : res.tracks.isEmpty)
        } catch {
            guard generation == searchGeneration else { return }
            searchError = error.localizedDescription
        }
        searchLoading = false
    }

    // MARK: - Native Navigation Routing

    public func pushRoute(_ route: AppRoute) {
        switch destination {
        case .home:
            if homePath.last != route { homePath.append(route) }
        case .listening:
            if listeningPath.last != route { listeningPath.append(route) }
        case .library:
            if libraryPath.last != route { libraryPath.append(route) }
        case .search:
            if searchPath.last != route { searchPath.append(route) }
        }
    }

    public func popToRoot(for tab: MainDestination) {
        switch tab {
        case .home: homePath.removeAll()
        case .listening: listeningPath.removeAll()
        case .library: libraryPath.removeAll()
        case .search: searchPath.removeAll()
        }
    }

    public func openCollection(_ spec: CollectionRouteSpec) {
        pushRoute(.collection(spec))
    }

    public func isCategoryFavorited(_ spec: CollectionRouteSpec) -> Bool {
        favoriteCategoryKeys.contains(spec.favoriteKey)
    }

    public func toggleFavoriteCategory(_ spec: CollectionRouteSpec) {
        let key = spec.favoriteKey
        if favoriteCategoryKeys.contains(key) {
            favoriteCategoryKeys.remove(key)
            showToast("已取消收藏「\(spec.title)」")
        } else {
            favoriteCategoryKeys.insert(key)
            showToast("已收藏分类「\(spec.title)」")
        }
        UserDefaults.standard.set(Array(favoriteCategoryKeys).sorted(), forKey: "xmpro.favoriteCategoryKeys")
    }

    public func openAlbum(albumId: String, seed: Album? = nil) {
        if albumId.hasPrefix("rss:") {
            openCustomAlbum(id: albumId)
            return
        }
        guard let cleanId = try? XmlyIdentifiers.identifier(albumId) else { return }
        pushRoute(.album(id: cleanId, seed: seed))
    }

    public func openCustomAlbum(id: String) {
        if let custom = customAlbums.first(where: { $0.id == id }),
           custom.kind == .ximalaya,
           let xmlyId = custom.ximalayaAlbumId {
            let seed = try? Album(
                rawId: xmlyId,
                title: custom.title,
                artist: custom.author,
                intro: custom.intro,
                coverUrl: custom.coverUrl,
                total: custom.episodes.count
            )
            openAlbum(albumId: xmlyId, seed: seed)
            return
        }
        pushRoute(.customAlbum(id: id))
    }

    public func refreshCustomAlbums() {
        customAlbums = container.customAlbums()
    }

    public func importAlbumFromUrl(_ rawInput: String, customTitle: String? = nil) async throws -> CustomPodcastAlbum {
        customAlbumImporting = true
        defer { customAlbumImporting = false }
        let client = (try? container.client(container.activeAccount)) ?? XmlyClient(http: container.http)
        let imported = try await container.rssClient.importFromInput(
            rawInput,
            customTitle: customTitle,
            xmlyClient: client
        )
        customAlbums = container.saveCustomAlbum(imported)
        showToast("已添加到资料库：\(imported.title)")
        return imported
    }

    public func refreshCustomAlbum(_ album: CustomPodcastAlbum) async {
        guard customAlbumRefreshingId == nil else { return }
        customAlbumRefreshingId = album.id
        defer { customAlbumRefreshingId = nil }
        do {
            let client = (try? container.client(container.activeAccount)) ?? XmlyClient(http: container.http)
            let updated = try await container.rssClient.refresh(album, xmlyClient: client)
            customAlbums = container.saveCustomAlbum(updated)
            showToast("已更新《\(updated.title)》（共 \(updated.episodes.count) 集）")
        } catch {
            showToast("更新失败：\(error.localizedDescription)")
        }
    }

    public func removeCustomAlbum(id: String) {
        customAlbums = container.removeCustomAlbum(id: id)
        showToast("已从资料库移除")
    }

    public func playCustomAlbum(_ album: CustomPodcastAlbum, startingAt track: Track, resumePositionMs: Int64 = 0) {
        guard let idx = album.episodes.firstIndex(where: { $0.id == track.id }) else {
            playSingle(track, resumePositionMs: resumePositionMs)
            return
        }
        startTrack(track, resumePositionMs: resumePositionMs, queue: QueueSelection(album.episodes))
        queueIndex = idx
    }

    public func openUser(uid: String) {
        socialSheetKind = nil
        pushRoute(.user(uid: uid))
    }

    public func openAuthor(uid: String?, name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uid, let cleanUid = try? XmlyIdentifiers.identifier(uid), !cleanUid.isEmpty {
            openUser(uid: cleanUid)
            return
        }
        guard !trimmedName.isEmpty else { return }
        Task {
            do {
                let client = try container.client(container.activeAccount)
                let res = try await client.search(query: trimmedName, kind: "album", page: 1, pageSize: 10)
                if let exact = res.albums.first(where: { $0.artist == trimmedName && $0.artistUid != nil }),
                   let resolvedUid = exact.artistUid {
                    openUser(uid: resolvedUid)
                    return
                }
                if let anyUid = res.albums.first(where: { $0.artistUid != nil })?.artistUid {
                    openUser(uid: anyUid)
                    return
                }
            } catch {}
            // Fallback to searching albums by author name in Search tab
            destination = .search
            popToRoot(for: .search)
            searchQuery = trimmedName
            performSearch(kind: "album")
        }
    }

    public func closeAlbum() {
        switch destination {
        case .home: if !homePath.isEmpty { homePath.removeLast() }
        case .listening: if !listeningPath.isEmpty { listeningPath.removeLast() }
        case .library: if !libraryPath.isEmpty { libraryPath.removeLast() }
        case .search: if !searchPath.isEmpty { searchPath.removeLast() }
        }
    }

    public func closeUser() {
        closeAlbum()
    }

    private func loadAlbumInitial(albumId: String) async {
        albumLoading = true
        albumError = nil
        do {
            let client = try container.client(container.activeAccount)
            let isLoggedIn = signedIn
            async let page1Req = client.album(albumId: albumId, page: 1)
            async let historyReq: [HistoryRecord] = {
                guard isLoggedIn else { return [] }
                return (try? await XmlyHistory(client: client).newest(limit: 100)) ?? []
            }()

            let page1 = try await page1Req
            guard openAlbumId == albumId else { return }
            albumInfo = page1.album
            albumTracks = page1.tracks
            albumTotal = max(page1.total, page1.tracks.count)
            loadedAlbumPages = [1]
            albumRangeStart = 1
            albumRangeEnd = min(100, max(1, albumTotal))

            let hist = await historyReq
            if openAlbumId == albumId {
                albumResume = hist.first(where: { $0.track.albumKey == albumId })
                    ?? localPositions[albumId]?.first.map { HistoryRecord(track: $0.track, positionSeconds: $0.positionSeconds, updatedAt: $0.at) }
            }
        } catch {
            if openAlbumId == albumId {
                albumError = error.localizedDescription
            }
        }
        if openAlbumId == albumId {
            albumLoading = false
        }
    }

    public var visibleAlbumTracks: [Track] {
        guard !albumTracks.isEmpty else { return [] }
        let s = max(0, albumRangeStart - 1)
        let e = min(albumTracks.count - 1, max(s, albumRangeEnd - 1))
        if s >= albumTracks.count { return [] }
        return Array(albumTracks[s...e])
    }

    public func setAlbumRange(start: Int, end: Int) {
        guard let albumId = openAlbumId, albumTotal > 0 else { return }
        let clampedStart = max(1, min(start, albumTotal))
        let clampedEnd = max(clampedStart, min(end, albumTotal))
        albumRangeStart = clampedStart
        albumRangeEnd = clampedEnd

        let firstPage = (clampedStart - 1) / XmlyIdentifiers.albumPageSize + 1
        let lastPage = (clampedEnd - 1) / XmlyIdentifiers.albumPageSize + 1
        let missing = (firstPage...lastPage).filter { !loadedAlbumPages.contains($0) }
        guard !missing.isEmpty else { return }

        Task {
            albumLoading = true
            do {
                let client = try container.client(container.activeAccount)
                var merged = Dictionary(uniqueKeysWithValues: albumTracks.map { ($0.id, $0) })
                for p in missing {
                    let res = try await client.album(albumId: albumId, page: p)
                    guard openAlbumId == albumId else { return }
                    loadedAlbumPages.insert(p)
                    for t in res.tracks { merged[t.id] = t }
                }
                albumTracks = merged.values.sorted { a, b in
                    let pa = a.officialPosition ?? a.orderNo ?? Int.max
                    let pb = b.officialPosition ?? b.orderNo ?? Int.max
                    return pa < pb
                }
            } catch {
                showToast(error.localizedDescription)
            }
            if openAlbumId == albumId { albumLoading = false }
        }
    }

    // MARK: - Playback & Queue

    public func playSingle(_ track: Track, resumePositionMs: Int64 = 0) {
        playQueue([track], index: 0, resumePositionMs: resumePositionMs)
    }

    public func playInAlbum(_ track: Track, resumePositionMs: Int64 = 0) {
        let aid = track.albumKey
        guard !aid.isEmpty else {
            playSingle(track, resumePositionMs: resumePositionMs)
            return
        }
        if container.downloads.hasLocal(trackId: track.id) {
            startTrack(track, resumePositionMs: resumePositionMs, queue: QueueSelection(single: track))
            return
        }
        startTrack(track, resumePositionMs: resumePositionMs, locateAlbum: true)
    }

    public func playFromAlbumTracks(_ tracks: [Track], albumId: String, total: Int, startingAt track: Track, resumePositionMs: Int64 = 0) {
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) {
            var lower = idx
            var upper = idx
            while lower > 0 && Self.adjacent(tracks[lower - 1], tracks[lower]) { lower -= 1 }
            while upper + 1 < tracks.count && Self.adjacent(tracks[upper], tracks[upper + 1]) { upper += 1 }
            let selection = QueueSelection(Array(tracks[lower...upper]), albumId: albumId, total: total)
            startTrack(tracks[idx], resumePositionMs: resumePositionMs, queue: selection)
        } else {
            playInAlbum(track, resumePositionMs: resumePositionMs)
        }
    }

    public func playUpdates(startingAt track: Track) {
        let list = updates.map { $0.track }
        if let idx = list.firstIndex(where: { $0.id == track.id }) {
            playQueue(list, index: idx, resumePositionMs: 0)
        } else {
            playSingle(track)
        }
    }

    public func playQueue(_ queue: [Track], index: Int, resumePositionMs: Int64 = 0) {
        guard !queue.isEmpty else { return }
        let safeIdx = max(0, min(index, queue.count - 1))
        startTrack(queue[safeIdx], resumePositionMs: resumePositionMs, queue: QueueSelection(queue))
    }

    public func selectQueueTrack(_ track: Track) {
        guard queueAll.contains(where: { $0.id == track.id }) else { return }
        startTrack(track, resumePositionMs: 0)
    }

    public func setQueueRange(start: Int, end: Int) {
        guard !queueAll.isEmpty else { return }
        let clampedStart = max(1, min(start, queueAll.count))
        let clampedEnd = max(clampedStart, min(end, queueAll.count))
        queueRangeStart = clampedStart
        queueRangeEnd = clampedEnd
    }

    public func toggleQueueLoopMode() {
        queueLoopMode = (queueLoopMode == .sequential) ? .repeatOne : .sequential
        if queueLoopMode == .repeatOne {
            invalidatePreload()
        }
        showToast("已切换为\(queueLoopMode.label)")
    }

    public func toggleQueueReversed() {
        queueReversed.toggle()
    }

    /// Re-anchors the playback list around the currently playing episode (up to 15 tracks above for
    /// instant upward scroll + 85 tracks below = 100-item window), and fetches real album total/next
    /// page if needed (especially after cold session restore).
    public func prepareQueueForPresentation() {
        guard !queueAll.isEmpty else { return }
        syncQueueRangeForIndex(queueIndex)

        if !queueAlbumId.isEmpty && !queueAlbumId.hasPrefix("rss:") && queueAlbumTotal <= queueAll.count {
            let aid = queueAlbumId
            Task { [weak self] in
                await self?.refreshQueueAlbumMetadataIfNeeded(albumId: aid)
                guard let self, self.queueAlbumId == aid else { return }
                let upcoming = self.queueRangeEnd - (self.queueIndex + 1)
                if upcoming < 30 && self.hasMoreAlbumQueuePages {
                    self.loadMoreQueueItems(step: 50)
                }
            }
        } else {
            let upcoming = queueRangeEnd - (queueIndex + 1)
            if upcoming < 30 && hasMoreAlbumQueuePages {
                loadMoreQueueItems(step: 50)
            }
        }
    }

    /// Expands the visible queue DOWNWARD by `step` (default 50) episodes,
    /// fetching the next album API page automatically when reaching the end of loaded tracks.
    public func loadMoreQueueItems(step: Int = 50) {
        Task { await loadMoreQueueItemsAsync(step: step) }
    }

    public func loadMoreQueueItemsAsync(step: Int = 50) async {
        guard !queueAll.isEmpty else { return }
        let desiredEnd = queueRangeEnd + max(1, step)
        if desiredEnd <= queueAll.count {
            queueRangeEnd = desiredEnd
            return
        }
        if queueRangeEnd < queueAll.count {
            queueRangeEnd = queueAll.count
        }
        guard hasMoreAlbumQueuePages, !queueLoadingMore else { return }
        let albumId = queueAlbumId
        let nextPage = (lastLoadedOfficialPosition / XmlyIdentifiers.albumPageSize) + 1
        if queueTotalPages > 0 && nextPage > queueTotalPages { return }

        let generation = queueGeneration
        queueLoadingMore = true
        defer { if queueGeneration == generation { queueLoadingMore = false } }
        guard let client = try? container.client(container.activeAccount),
              let res = try? await client.album(albumId: albumId, page: nextPage) else { return }
        guard queueGeneration == generation, queueAlbumId == albumId else { return }
        if res.total > queueAlbumTotal {
            queueAlbumTotal = res.total
        }
        mergeAlbumTracksIntoQueue(res.tracks, expandBottomBy: step)
    }

    /// Expands the visible queue UPWARD by `step` (default 50) earlier episodes,
    /// fetching the previous album API page automatically when reaching the top of loaded tracks.
    public func loadPreviousQueueItems(step: Int = 50) async {
        guard !queueAll.isEmpty else { return }
        if queueRangeStart > 1 {
            queueRangeStart = max(1, queueRangeStart - max(1, step))
            return
        }
        guard hasPreviousAlbumQueuePages, !queueLoadingPrevious else { return }
        let albumId = queueAlbumId
        let firstPos = firstLoadedOfficialPosition
        guard firstPos > 1 else { return }
        let prevPage = max(1, (firstPos - 2) / XmlyIdentifiers.albumPageSize + 1)

        let generation = queueGeneration
        queueLoadingPrevious = true
        defer { if queueGeneration == generation { queueLoadingPrevious = false } }
        guard let client = try? container.client(container.activeAccount),
              let res = try? await client.album(albumId: albumId, page: prevPage) else { return }
        guard queueGeneration == generation, queueAlbumId == albumId else { return }
        if res.total > queueAlbumTotal {
            queueAlbumTotal = res.total
        }
        mergeAlbumTracksIntoQueue(res.tracks, expandTopBy: step)
    }

    private func mergeAlbumTracksIntoQueue(_ incoming: [Track], expandTopBy: Int = 0, expandBottomBy: Int = 0) {
        let currentId = playingTrack?.id
        let oldFirstId = queueAll.indices.contains(queueRangeStart - 1) ? queueAll[queueRangeStart - 1].id : nil
        let oldLastId = queueAll.indices.contains(queueRangeEnd - 1) ? queueAll[queueRangeEnd - 1].id : nil

        var byId = Dictionary(queueAll.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for t in incoming {
            byId[t.id] = t
        }
        let sorted = byId.values.sorted { a, b in
            let pa = a.officialPosition ?? a.orderNo ?? Int.max
            let pb = b.officialPosition ?? b.orderNo ?? Int.max
            if pa != pb { return pa < pb }
            return a.id < b.id
        }
        queueAll = sorted
        if let currentId, let newIdx = sorted.firstIndex(where: { $0.id == currentId }) {
            queueIndex = newIdx
        }
        let anchorStart = oldFirstId.flatMap { id in sorted.firstIndex(where: { $0.id == id }).map { $0 + 1 } } ?? max(1, queueIndex + 1)
        let anchorEnd = oldLastId.flatMap { id in sorted.firstIndex(where: { $0.id == id }).map { $0 + 1 } } ?? min(sorted.count, anchorStart + 99)

        queueRangeStart = max(1, anchorStart - expandTopBy)
        queueRangeEnd = min(sorted.count, max(queueRangeStart, anchorEnd + expandBottomBy))
    }

    private func syncQueueRangeForIndex(_ idx: Int) {
        guard !queueAll.isEmpty else {
            queueRangeStart = 1
            queueRangeEnd = 100
            return
        }
        let safeIdx = max(0, min(idx, queueAll.count - 1))
        // Keep up to 15 episodes above current (so upward swipe immediately reveals earlier tracks)
        // and ~85 episodes below (total 100-item window); QueueSheet scrolls straight to current row!
        let start = max(1, (safeIdx + 1) - 15)
        let end = min(queueAll.count, max(safeIdx + 1 + 84, start + 99))
        queueRangeStart = start
        queueRangeEnd = end
    }

    private struct QueueSelection {
        let tracks: [Track]
        let albumId: String
        let total: Int

        init(_ tracks: [Track], albumId: String = "", total: Int = 0) {
            self.tracks = tracks
            self.albumId = albumId
            self.total = albumId.isEmpty ? tracks.count : total
        }

        init(single track: Track) {
            self.init([track], albumId: (track.officialPosition ?? track.orderNo ?? 0) > 0 ? track.albumKey : "")
        }
    }

    private static func adjacent(_ left: Track, _ right: Track) -> Bool {
        guard let first = left.officialPosition, let second = right.officialPosition else { return true }
        return second == first + 1
    }

    private func resetQueueTasks() {
        queueGeneration += 1
        queueExpandTask?.cancel()
        queueExpandTask = nil
        queueLoadingMore = false
        queueLoadingPrevious = false
    }

    private func maybeFetchNextQueuePage() {
        guard !queueAlbumId.isEmpty, !queueLoadingMore, queueExpandTask == nil else { return }
        let remaining = queueAll.count - 1 - queueIndex
        guard remaining <= 20, hasMoreAlbumQueuePages else { return }
        let nextPage = (lastLoadedOfficialPosition / XmlyIdentifiers.albumPageSize) + 1
        if queueTotalPages > 0 && nextPage > queueTotalPages { return }
        let albumId = queueAlbumId
        let generation = queueGeneration
        queueExpandTask = Task {
            defer { if generation == queueGeneration { queueExpandTask = nil } }
            guard let client = try? container.client(container.activeAccount),
                  let res = try? await client.album(albumId: albumId, page: nextPage) else { return }
            guard !Task.isCancelled, generation == queueGeneration, queueAlbumId == albumId else { return }
            if res.total > queueAlbumTotal {
                queueAlbumTotal = res.total
            }
            mergeAlbumTracksIntoQueue(res.tracks, expandBottomBy: 50)
        }
    }

    private func cancelPlaybackRequest() {
        playSeq += 1
        playbackTask?.cancel()
        playbackTask = nil
        recoveryTask?.cancel()
        recoveryTask = nil
        pendingTrackId = nil
        playbackResolving = false
    }

    private func startTrack(_ requested: Track, resumePositionMs: Int64, queue: QueueSelection? = nil,
                            locateAlbum: Bool = false, resetRecovery: Bool = true,
                            preferredProvider: AudioSourceProvider? = nil,
                            excludedProviders: Set<AudioSourceProvider> = []) {
        cancelPlaybackRequest()
        let canReusePreload = (preferredProvider == nil && excludedProviders.isEmpty && resetRecovery)
        let targetIsPreloaded = (prefetchedNext?.trackId == requested.id)
            || (preloadingTrackId == requested.id)
            || player.isPreloaded(mediaId: requested.id)
        if !canReusePreload || !targetIsPreloaded {
            invalidatePreload()
        } else if preloadingTrackId != requested.id {
            preloadTask?.cancel()
            preloadTask = nil
            preloadingTrackId = nil
        }
        preloadFailedTrackIds.removeAll()
        let seq = playSeq
        if resetRecovery { recoveryCount = 0 }
        if playingTrack?.id != requested.id || resetRecovery {
            currentTrackFailedProviders = excludedProviders
        } else {
            currentTrackFailedProviders.formUnion(excludedProviders)
        }
        lastRequestedResumeMs = max(0, resumePositionMs)
        pendingTrackId = requested.id
        playbackResolving = true
        playbackTask = Task {
            var track = requested
            var selection = queue
            if locateAlbum && !requested.isCustomStream {
                let hint = requested.officialPosition ?? requested.orderNo ?? requested.episode ?? XmlyIdentifiers.episodeHint(requested.title)
                if let client = try? container.client(container.activeAccount),
                   let page = try? await client.albumPageWith(albumId: requested.albumKey, trackId: requested.id, hintOrdinal: hint),
                   let located = page.tracks.first(where: { $0.id == requested.id }) {
                    selection = QueueSelection(page.tracks, albumId: requested.albumKey, total: page.total)
                    track = mergeTrackMetadata(primary: located, fallback: requested)
                } else {
                    selection = QueueSelection(single: requested)
                }
            } else if locateAlbum && requested.isCustomStream {
                if let custom = customAlbums.first(where: { $0.id == requested.albumKey }),
                   !custom.episodes.isEmpty {
                    selection = QueueSelection(custom.episodes)
                } else {
                    selection = QueueSelection(single: requested)
                }
            }
            guard seq == playSeq else { return }
            do {
                let localUrl = container.downloads.localFile(trackId: track.id)
                var segment = officialSkipSegment?.albumId == track.albumKey ? officialSkipSegment : nil
                if localUrl == nil, !track.isCustomStream, skipTrimEnabled, skipTrimMode == "smart", segment == nil,
                   !track.albumKey.isEmpty, let client = try? container.client(container.activeAccount) {
                    segment = try? await client.skipSegment(albumId: track.albumKey)
                    try Task.checkCancellation()
                }
                let finalUrl: URL
                var finalHeaders: [String: String] = [:]
                var resolvedTrack = track
                var qualityLabel = "本地文件"
                var resolvedProvider: AudioSourceProvider = .local
                var failoverNotice: String? = nil
                var trackRequiresReward = false
                var trackRewardAccount: String? = nil

                if let localUrl {
                    finalUrl = localUrl
                } else {
                    let expectedTotal = max(selection?.total ?? 0, queueAlbumTotal)
                    let resolved: ResolvedAudio
                    if canReusePreload, let cached = consumeValidPrefetched(for: track.id) {
                        resolved = cached.resolved
                    } else if canReusePreload, preloadingTrackId == track.id, let inflight = preloadTask {
                        let awaited = await inflight.value
                        guard seq == playSeq else { return }
                        if let awaited, isPrefetchedValid(awaited, for: track.id) {
                            if prefetchedNext?.trackId == track.id { prefetchedNext = nil }
                            resolved = awaited.resolved
                        } else {
                            resolved = try await resolveMultiSource(
                                track: track,
                                quality: qualitySetting,
                                albumTotal: expectedTotal,
                                preferredProvider: preferredProvider,
                                excludedProviders: excludedProviders
                            )
                        }
                    } else {
                        resolved = try await resolveMultiSource(
                            track: track,
                            quality: qualitySetting,
                            albumTotal: expectedTotal,
                            preferredProvider: preferredProvider,
                            excludedProviders: excludedProviders
                        )
                    }
                    guard seq == playSeq else { return }
                    guard resolved.track.id == track.id, let url = URL(string: resolved.url) else {
                        throw XmlyError("invalid_media", "音频地址无效")
                    }
                    finalUrl = url
                    finalHeaders = resolved.headers
                    resolvedTrack = resolved.track
                    qualityLabel = resolved.actualQuality
                    resolvedProvider = resolved.provider
                    failoverNotice = resolved.failoverReason
                    trackRequiresReward = resolved.requiresReward
                    trackRewardAccount = resolved.requiresReward ? resolved.accountIdentity : nil
                }

                guard seq == playSeq, !expireSleepTimerIfNeeded() else { return }
                let nextQueue = selection?.tracks ?? queueAll
                guard let index = nextQueue.firstIndex(where: { $0.id == track.id }) else {
                    throw XmlyError("queue_changed", "播放列表已更新，请重新选择")
                }
                if player.hasMedia(), playingTrack?.id != track.id {
                    flushVipListeningDebit(minSeconds: 15)
                    syncProgress(force: true)
                }
                if let selection {
                    resetQueueTasks()
                    queueAll = selection.tracks
                    queueAlbumId = selection.albumId
                    queueAlbumTotal = selection.total
                }
                queueIndex = index
                syncQueueRangeForIndex(index)
                officialSkipSegment = segment
                outroSkippedTrackId = nil
                playingRequiresReward = trackRequiresReward
                playingRewardAccountIdentity = trackRewardAccount
                playingMetadataDurationSec = max(resolvedTrack.duration, track.duration)
                suspectedVoiceRiskControl = false
                pendingVipDebitSeconds = 0
                trackStartedAtMs = ServerClock.shared.now()
                let durMs = Int64(max(resolvedTrack.duration, track.duration) * 1000)
                var startMs = max(0, resumePositionMs)
                if startMs == 0 && skipTrimEnabled {
                    let introMs = effectiveIntroMs()
                    if introMs > 0 {
                        startMs = durMs > 0 ? min(introMs, max(0, durMs - 2_000)) : introMs
                    }
                }

                let finalTrack = mergeTrackMetadata(primary: resolvedTrack, fallback: track)
                playingTrack = finalTrack
                playingQuality = qualityLabel
                playingSourceProvider = resolvedProvider
                refreshSourceHealth()
                progress.durationMs = durMs
                progress.positionMs = startMs
                pendingTrackId = nil
                playbackResolving = false
                let subtitle = [finalTrack.album, finalTrack.artist].filter { !$0.isEmpty }.joined(separator: " · ")

                if let failoverNotice {
                    let now = Date()
                    if lastFailoverToastProvider != resolvedProvider || now.timeIntervalSince(lastFailoverToastAt) > 120 {
                        lastFailoverToastProvider = resolvedProvider
                        lastFailoverToastAt = now
                        showToast(failoverNotice)
                    }
                }

                player.start(
                    url: finalUrl,
                    headers: finalHeaders,
                    title: finalTrack.title,
                    artist: subtitle,
                    album: finalTrack.album,
                    artworkUrl: finalTrack.coverUrl,
                    mediaId: finalTrack.id,
                    durationMs: durMs,
                    startPositionMs: startMs
                )
                saveCurrentSession()
                maybeFetchNextQueuePage()
                if !isInBackground && danmakuEnabled && !finalTrack.isCustomStream {
                    prefetchDanmaku(trackNumber: track.number)
                } else if finalTrack.isCustomStream {
                    danmakuEntries = []
                }
            } catch {
                guard seq == playSeq else { return }
                pendingTrackId = nil
                playbackResolving = false
                player.endBackgroundTransition()
                refreshSourceHealth()
                showToast(error.localizedDescription)
            }
        }
    }

    private func resolveMultiSource(
        track: Track,
        quality: String,
        albumTotal: Int,
        preferredProvider: AudioSourceProvider?,
        excludedProviders: Set<AudioSourceProvider>,
        isPrefetch: Bool = false
    ) async throws -> ResolvedAudio {
        if let directUrl = track.streamUrl, !directUrl.isEmpty {
            return ResolvedAudio(
                url: directUrl,
                headers: ["User-Agent": XmlyUserAgent.mobileWeb],
                requiresReward: false,
                track: track,
                actualQuality: "rss_audio",
                accountIdentity: XmlyClient.anonymous,
                provider: .rss
            )
        }
        let inCooldown = container.isAccountInCooldown(container.activeAccount)
        let routes = container.sourceRouter.planRoutes(
            strategy: sourceStrategy,
            signedIn: signedIn,
            accountInCooldown: inCooldown,
            trackKnownPaid: track.isPaid,
            preferredProvider: preferredProvider,
            excludedProviders: excludedProviders
        )
        guard !routes.isEmpty else {
            throw XmlyError("no_source", "暂无可用播放源，请检查网络或账号状态")
        }

        var primaryFailure: Error?
        var lastError: Error?

        for (idx, provider) in routes.enumerated() {
            try Task.checkCancellation()
            let hasFallback = idx < routes.count - 1
            switch provider {
            case .ximalaya:
                do {
                    let res = try await resolveXimalayaWithRetry(
                        trackNumber: track.number,
                        quality: quality,
                        knownPaid: track.isPaid,
                        fastFail: hasFallback || isPrefetch,
                        allowPlaybackClaim: !isPrefetch
                    )
                    container.sourceRouter.health.recordSuccess(.ximalaya)
                    if primaryFailure != nil {
                        return res.withFailoverReason(PlaybackSourceRouter.failoverBannerMessage(from: primaryFailure, switchedTo: .ximalaya))
                    }
                    return res
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    if primaryFailure == nil { primaryFailure = error }
                    let impact = PlaybackSourceRouter.healthImpact(for: error, provider: .ximalaya, signedIn: signedIn)
                    if impact.shouldRecordFailure {
                        container.sourceRouter.health.recordFailure(
                            .ximalaya,
                            immediateCooldownSeconds: impact.immediateCooldownSeconds,
                            reason: error.localizedDescription
                        )
                    }
                    if !hasFallback || !PlaybackSourceRouter.isFailoverEligibleError(error) {
                        throw error
                    }
                }

            case .tingyou:
                do {
                    let enrichedForMatch = await enrichTrackAlbumMetadataIfNeeded(track)
                    let resolvedAlbumTotal = max(albumTotal, enrichedForMatch.albumTotal)
                    let res = try await container.sourceRouter.tingyou.resolve(
                        track: enrichedForMatch.track,
                        albumTotal: resolvedAlbumTotal
                    )
                    container.sourceRouter.health.recordSuccess(.tingyou)
                    let reason: String?
                    if let primaryFailure {
                        reason = PlaybackSourceRouter.failoverBannerMessage(from: primaryFailure, switchedTo: .tingyou)
                    } else if sourceStrategy == .auto && inCooldown {
                        reason = "账号风控冷却中，已自动使用听友备用源"
                    } else if sourceStrategy == .auto && !signedIn && track.isPaid == true {
                        reason = "未登录账号，已自动使用听友备用源"
                    } else {
                        reason = nil
                    }
                    return res.withFailoverReason(reason)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let code = (error as? XmlyError)?.code ?? ""
                    let impact = PlaybackSourceRouter.healthImpact(for: error, provider: .tingyou, signedIn: signedIn)
                    if impact.shouldRecordFailure {
                        container.sourceRouter.health.recordFailure(
                            .tingyou,
                            immediateCooldownSeconds: impact.immediateCooldownSeconds,
                            reason: error.localizedDescription
                        )
                    }
                    if primaryFailure == nil { primaryFailure = error }
                    if lastError == nil { lastError = error }
                    if !hasFallback {
                        if let pCode = (primaryFailure as? XmlyError)?.code,
                           ["login_required", "rate_limited", "insufficient_quota", "preview_only", "permission_denied"].contains(pCode),
                           (code == "tingyou_no_match" || code == "tingyou_no_episode") {
                            throw XmlyError(pCode, "\(primaryFailure?.localizedDescription ?? "主源受限")，且听友备用源暂未收录该剧集", definitive: true)
                        }
                        throw lastError ?? error
                    }
                }

            case .rss, .local:
                continue
            }
        }
        throw lastError ?? XmlyError("network", "音频解析失败")
    }

    /// 合并主备 Track 元信息，避免喜马拉雅 `baseInfo` 缺失 `orderNo`/`officialPosition`/`nickname` 时抹掉原有分集序号与主播信息。
    private func mergeTrackMetadata(primary: Track, fallback: Track) -> Track {
        (try? Track(
            rawId: primary.id,
            title: primary.title.isEmpty ? fallback.title : primary.title,
            artist: primary.artist.isEmpty ? fallback.artist : primary.artist,
            artistUid: primary.artistUid ?? fallback.artistUid,
            album: primary.album.isEmpty ? fallback.album : primary.album,
            albumId: primary.albumKey.isEmpty ? fallback.albumKey : primary.albumKey,
            duration: primary.duration > 0 ? primary.duration : fallback.duration,
            orderNo: primary.orderNo ?? fallback.orderNo,
            episode: primary.episode ?? fallback.episode,
            officialPosition: primary.officialPosition ?? fallback.officialPosition,
            direction: primary.direction != 0 ? primary.direction : fallback.direction,
            audioExt: primary.audioExt ?? fallback.audioExt,
            isPaid: primary.isPaid ?? fallback.isPaid,
            isAuthorized: primary.isAuthorized ?? fallback.isAuthorized,
            coverUrl: primary.coverUrl ?? fallback.coverUrl,
            intro: primary.intro.isEmpty ? fallback.intro : primary.intro
        )) ?? primary
    }

    /// 在使用听友备用源匹配前，若当前 Track 缺少专辑名或主播名（例如旧持久化会话或部分单集入口），自动按 albumKey 补齐真实专辑名与总集数。
    private func enrichTrackAlbumMetadataIfNeeded(_ track: Track) async -> (track: Track, albumTotal: Int) {
        let aid = track.albumKey
        guard !aid.isEmpty else { return (track, 0) }
        var current = track
        var total = 0
        // 1. 优先从内存已知数据（订阅/队列/历史）零耗时补齐
        if current.album.isEmpty || current.artist.isEmpty {
            if let sub = subscriptions.first(where: { $0.album.id == aid }) {
                current = AppContainer.fillMissingAlbumMetadata(
                    on: current,
                    title: sub.album.title,
                    artist: sub.album.artist,
                    artistUid: sub.album.artistUid,
                    coverUrl: sub.album.coverUrl
                )
                total = max(total, sub.album.total)
            }
            if let sibling = queueAll.first(where: { $0.albumKey == aid && (!$0.album.isEmpty || !$0.artist.isEmpty) }) {
                current = AppContainer.fillMissingAlbumMetadata(
                    on: current,
                    title: sibling.album,
                    artist: sibling.artist,
                    artistUid: sibling.artistUid,
                    coverUrl: sibling.coverUrl
                )
                total = max(total, queueAlbumTotal)
            }
            if let hist = history.first(where: { $0.track.albumKey == aid && (!$0.track.album.isEmpty || !$0.track.artist.isEmpty) }) {
                current = AppContainer.fillMissingAlbumMetadata(
                    on: current,
                    title: hist.track.album,
                    artist: hist.track.artist,
                    artistUid: hist.track.artistUid,
                    coverUrl: hist.track.coverUrl
                )
            }
        }
        if !current.album.isEmpty && !current.artist.isEmpty {
            return (current, total)
        }
        // 2. 通过容器级带缓存的公开只读专辑接口补齐（不碰 VIP 鉴权）
        let remote = await container.enrichTrackAlbumMetadataIfNeeded(current)
        return (remote.track, max(total, remote.albumTotal))
    }

    private func resolveXimalayaWithRetry(
        trackNumber: String,
        quality: String,
        knownPaid: Bool? = nil,
        fastFail: Bool = false,
        allowPlaybackClaim: Bool = true
    ) async throws -> ResolvedAudio {
        let delays: [UInt64] = fastFail ? [0, 800_000_000] : [0, 1_000_000_000, 2_500_000_000]
        var lastError: Error?
        var attemptedPlaybackClaim = false
        for wait in delays {
            try Task.checkCancellation()
            if wait > 0 { try await Task.sleep(nanoseconds: wait) }
            do {
                let client = try container.client(container.activeAccount)
                return try await client.resolve(number: trackNumber, quality: quality, knownPaid: knownPaid)
            } catch let err as XmlyError {
                lastError = err
                if err.code == "rate_limited", let identity = container.activeAccount {
                    container.recordRateLimit(identity: identity, retryAfter: err.retryAfter ?? 3600)
                    refreshAccounts()
                    throw err
                }
                if err.code == "insufficient_quota", let identity = container.activeAccount {
                    container.markQuotaExhausted(identity: identity)
                    refreshAccounts()
                }
                let recoverableAuth = err.code == "insufficient_quota" ||
                    err.code == "preview_only" ||
                    err.code == "quota_rejected"
                if allowPlaybackClaim && !attemptedPlaybackClaim && recoverableAuth && autoClaim,
                   let identity = container.activeAccount {
                    attemptedPlaybackClaim = true
                    do {
                        if let _ = try await container.claimForPlaybackIfNeeded(identity: identity) {
                            refreshAccounts()
                            let retryClient = try container.client(identity)
                            return try await retryClient.resolve(number: trackNumber, quality: quality, knownPaid: knownPaid)
                        }
                    } catch let claimErr as XmlyError {
                        refreshAccounts()
                        if claimErr.code == "rate_limited" {
                            throw claimErr
                        }
                    } catch {
                        refreshAccounts()
                    }
                }
                if err.definitive { throw err }
            } catch {
                lastError = error
            }
        }
        throw lastError ?? XmlyError("network", "音频解析失败")
    }

    private func handlePlaybackFailure(message: String, atMs: Int64) {
        guard let track = playingTrack, !playbackResolving, player.currentMediaId == track.id, player.wantsPlayback else { return }
        guard recoveryCount < 3 else {
            showToast(message)
            return
        }

        // 优先尝试无感切换至另一可用播放源，实现播放中异常秒级容灾（计入 recoveryCount 杜绝双源异常死循环）
        let currentSource = playingSourceProvider
        if currentSource != .local && currentSource != .rss && sourceStrategy != .ximalayaOnly {
            let alternate: AudioSourceProvider = (currentSource == .ximalaya) ? .tingyou : .ximalaya
            let canUseAlternate: Bool = {
                guard !currentTrackFailedProviders.contains(alternate) else { return false }
                if alternate == .ximalaya && container.isAccountInCooldown(container.activeAccount) && track.isPaid != false {
                    return false
                }
                return true
            }()
            if canUseAlternate {
                recoveryCount += 1
                currentTrackFailedProviders.insert(currentSource)
                container.sourceRouter.health.recordFailure(currentSource, reason: message)
                refreshSourceHealth()
                let excludedSnapshot = currentTrackFailedProviders
                showToast("当前线路播放异常，正在无缝切换至\(alternate.displayName)…")
                recoveryTask?.cancel()
                recoveryTask = Task {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    guard !Task.isCancelled, playingTrack?.id == track.id, player.wantsPlayback else { return }
                    startTrack(
                        track,
                        resumePositionMs: atMs,
                        resetRecovery: false,
                        preferredProvider: alternate,
                        excludedProviders: excludedSnapshot
                    )
                }
                return
            }
        }

        recoveryCount += 1
        showToast("网络波动，正在自动重连（\(recoveryCount)/3）…")
        let failedSnapshot = currentTrackFailedProviders
        recoveryTask?.cancel()
        recoveryTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, playingTrack?.id == track.id, player.wantsPlayback else { return }
            startTrack(
                track,
                resumePositionMs: atMs,
                resetRecovery: false,
                preferredProvider: currentSource == .local ? nil : currentSource,
                excludedProviders: failedSnapshot.subtracting([currentSource])
            )
        }
    }

    public func setSourceStrategy(_ strategy: PlaybackSourceStrategy) {
        sourceStrategy = strategy
        container.setSourceStrategy(strategy)
        invalidatePreload()
        showToast("播放源策略：\(strategy.label)")
    }

    public func setPreloadNextEnabled(_ enabled: Bool) {
        preloadNextEnabled = enabled
        container.setPreloadNextEnabled(enabled)
        if !enabled {
            invalidatePreload()
        } else {
            maybePreloadNextTrack()
        }
    }

    public func setForcePlaybackEnabled(_ enabled: Bool) {
        forcePlaybackEnabled = enabled
        container.setForcePlaybackEnabled(enabled)
        player.setForcePlayback(enabled)
        showToast(enabled ? "已开启强制防打断播放（混音持续播放）" : "已关闭强制播放（恢复常规锁屏独占播控）")
    }

    public func refreshSourceHealth() {
        sourceHealth = container.sourceRouter.health.snapshot()
    }

    public func resetSourceHealth() {
        container.sourceRouter.health.reset()
        container.sourceRouter.purgeCaches()
        container.clearAlbumMetadataCache()
        invalidatePreload()
        refreshSourceHealth()
        showToast("已重置播放源健康状态与匹配缓存")
    }

    // MARK: - Next-Episode Smart Preloader

    private func invalidatePreload(keepResolvedCache: Bool = false) {
        preloadTask?.cancel()
        preloadTask = nil
        preloadingTrackId = nil
        player.clearPreloaded()
        if !keepResolvedCache {
            prefetchedNext = nil
            preloadFailedTrackIds.removeAll()
        }
    }

    private func nextTrackForPreload() -> Track? {
        guard queueLoopMode != .repeatOne, !queueAll.isEmpty else { return nil }
        let nextIdx = queueIndex + 1
        guard queueAll.indices.contains(nextIdx) else { return nil }
        return queueAll[nextIdx]
    }

    private func isPrefetchedValid(_ entry: PrefetchedTrack, for trackId: String, now: Date = Date()) -> Bool {
        guard entry.trackId == trackId,
              entry.strategy == sourceStrategy,
              entry.quality == qualitySetting,
              entry.accountIdentity == container.activeAccount else {
            return false
        }
        return now.timeIntervalSince(entry.createdAt) < PlaybackPreloadPolicy.resolvedCacheTtlSeconds
    }

    private func consumeValidPrefetched(for trackId: String) -> PrefetchedTrack? {
        guard let entry = prefetchedNext else { return nil }
        prefetchedNext = nil
        return isPrefetchedValid(entry, for: trackId) ? entry : nil
    }

    private func hasReadyNextTrackForInstantAdvance() -> Bool {
        guard let next = nextTrackForPreload() else { return false }
        if container.downloads.localFile(trackId: next.id) != nil { return true }
        if let cached = prefetchedNext, isPrefetchedValid(cached, for: next.id) { return true }
        return false
    }

    private func computePreloadIntroMs(for track: Track) -> Int64 {
        guard skipTrimEnabled else { return 0 }
        let introMs = effectiveIntroMs()
        guard introMs > 0 else { return 0 }
        let durMs = Int64(max(0, track.duration) * 1000)
        return durMs > 0 ? min(introMs, max(0, durMs - 2_000)) : introMs
    }

    private func maybePreloadNextTrack() {
        guard let next = nextTrackForPreload(),
              let current = playingTrack,
              next.id != current.id else { return }

        let localUrl = container.downloads.localFile(trackId: next.id)
        let nextIsLocal = (localUrl != nil)
        let inCooldown = container.isAccountInCooldown(container.activeAccount)
        let nextPrimaryRoute: AudioSourceProvider? = nextIsLocal
            ? .local
            : (next.isCustomStream
                ? .rss
                : container.sourceRouter.planRoutes(
                    strategy: sourceStrategy,
                    signedIn: signedIn,
                    accountInCooldown: inCooldown,
                    trackKnownPaid: next.isPaid
                ).first)

        let outroMs = skipTrimEnabled ? effectiveOutroMs() : 0
        let decision = PlaybackPreloadPolicy.evaluate(
            enabled: preloadNextEnabled,
            isPlaying: progress.isPlaying,
            isResolving: playbackResolving,
            suspectedVoiceRiskControl: suspectedVoiceRiskControl,
            repeatOne: queueLoopMode == .repeatOne,
            sleepRemainingTracks: sleepRemainingTracks,
            isInBackground: isInBackground,
            positionMs: progress.positionMs,
            durationMs: progress.durationMs,
            outroSkipMs: outroMs,
            nextIsLocal: nextIsLocal,
            nextPrimaryRoute: nextPrimaryRoute,
            nextKnownPaid: next.isPaid,
            signedIn: signedIn,
            accountInCooldown: inCooldown
        )
        guard decision == .resolveAndBuffer else { return }

        let introMs = computePreloadIntroMs(for: next)

        // 1. 本地已下载文件：直接预挂起到 AVQueuePlayer，零网络请求
        if let localUrl {
            if !player.isPreloaded(mediaId: next.id, url: localUrl) {
                player.preload(url: localUrl, headers: [:], mediaId: next.id, startPositionMs: introMs)
            }
            return
        }

        // 2. 已预解析过且未过期：确保 AVPlayerItem 已处于轻量化预缓冲状态
        if let cached = prefetchedNext, isPrefetchedValid(cached, for: next.id) {
            if let url = URL(string: cached.resolved.url),
               !player.isPreloaded(mediaId: next.id, url: url) {
                player.preload(url: url, headers: cached.resolved.headers, mediaId: next.id, startPositionMs: introMs)
            }
            return
        }

        // 3. 避免重复请求正在解析或已静默失败的同一集
        guard preloadingTrackId != next.id, !preloadFailedTrackIds.contains(next.id) else { return }

        preloadTask?.cancel()
        preloadingTrackId = next.id
        let strategySnapshot = sourceStrategy
        let qualitySnapshot = qualitySetting
        let accountSnapshot = container.activeAccount
        let albumTotalSnapshot = queueAlbumTotal

        preloadTask = Task { [weak self] () -> PrefetchedTrack? in
            guard let self else { return nil }
            defer {
                if self.preloadingTrackId == next.id {
                    self.preloadingTrackId = nil
                }
            }
            do {
                let resolved = try await self.resolveMultiSource(
                    track: next,
                    quality: qualitySnapshot,
                    albumTotal: albumTotalSnapshot,
                    preferredProvider: nil,
                    excludedProviders: [],
                    isPrefetch: true
                )
                guard !Task.isCancelled,
                      self.sourceStrategy == strategySnapshot,
                      self.qualitySetting == qualitySnapshot,
                      self.container.activeAccount == accountSnapshot,
                      resolved.track.id == next.id,
                      let url = URL(string: resolved.url) else {
                    return nil
                }
                let entry = PrefetchedTrack(
                    trackId: next.id,
                    resolved: resolved,
                    strategy: strategySnapshot,
                    quality: qualitySnapshot,
                    accountIdentity: accountSnapshot,
                    createdAt: Date()
                )
                self.prefetchedNext = entry
                if self.nextTrackForPreload()?.id == next.id && self.preloadNextEnabled {
                    let freshIntroMs = self.computePreloadIntroMs(for: next)
                    self.player.preload(url: url, headers: resolved.headers, mediaId: next.id, startPositionMs: freshIntroMs)
                }
                self.refreshSourceHealth()
                return entry
            } catch is CancellationError {
                return nil
            } catch {
                self.preloadFailedTrackIds.insert(next.id)
                self.refreshSourceHealth()
                return nil
            }
        }
    }

    public func switchCurrentTrackSource() {
        guard let track = playingTrack, playingSourceProvider != .local, playingSourceProvider != .rss else { return }
        let target: AudioSourceProvider = (playingSourceProvider == .tingyou) ? .ximalaya : .tingyou
        let currentPos = progress.positionMs
        showToast("正在切换至\(target.displayName)…")
        startTrack(
            track,
            resumePositionMs: currentPos,
            resetRecovery: true,
            preferredProvider: target,
            excludedProviders: [playingSourceProvider]
        )
    }

    private func consumePendingVipDebit(minSeconds: Int) -> (identity: String, seconds: Int)? {
        guard !suspectedVoiceRiskControl,
              let identity = playingRewardAccountIdentity,
              !identity.isEmpty,
              identity != XmlyClient.anonymous else {
            return nil
        }
        let whole = Int(floor(pendingVipDebitSeconds))
        guard whole >= minSeconds else { return nil }
        pendingVipDebitSeconds -= Double(whole)
        return (identity, whole)
    }

    private func flushVipListeningDebit(minSeconds: Int) {
        guard let batch = consumePendingVipDebit(minSeconds: minSeconds) else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.submitVipDebitBatch(identity: batch.identity, seconds: batch.seconds)
        }
    }

    private func flushVipListeningDebitAsync(minSeconds: Int) async {
        guard let batch = consumePendingVipDebit(minSeconds: minSeconds) else { return }
        await submitVipDebitBatch(identity: batch.identity, seconds: batch.seconds)
    }

    private func submitVipDebitBatch(identity: String, seconds: Int) async {
        do {
            if let _ = try await container.reportListeningDebit(identity: identity, seconds: seconds) {
                refreshAccounts()
            }
        } catch {
            // 不重放结果不确定的扣时请求；刷新账号以同步可能触发的冷却状态
            refreshAccounts()
        }
    }

    private func handleTrackEnded(mediaId: String?) {
        guard let track = playingTrack, mediaId == track.id, !expireSleepTimerIfNeeded(), !playbackResolving, finishingTrackId != track.id else { return }
        // 官方音频流替换风控急停：防止 8 秒限制提示音播完后自动连播下一集滚雪球
        if suspectedVoiceRiskControl || XmlyRewards.isSuspectedVoiceRestriction(
            requiresReward: playingRequiresReward,
            metadataDurationSec: playingMetadataDurationSec,
            actualDurationMs: player.actualAssetDurationMs
        ) {
            suspectedVoiceRiskControl = true
            pendingVipDebitSeconds = 0
            player.endBackgroundTransition()
            if let id = playingRewardAccountIdentity, !id.isEmpty, id != XmlyClient.anonymous {
                container.recordRateLimit(identity: id, retryAfter: 24 * 3600)
                refreshAccounts()
            }
            showToast("检测到官方限制提示音，已停止连播并进入 24 小时冷却保护")
            return
        }

        syncProgress(force: true)
        saveCurrentSession()
        if sleepRemainingTracks > 0 {
            sleepRemainingTracks -= 1
            if sleepRemainingTracks == 0 {
                flushVipListeningDebit(minSeconds: 15)
                player.endBackgroundTransition()
                showToast("定时已到，已暂停播放")
                return
            }
        }
        let repeatCurrent = (queueLoopMode == .repeatOne)
        let finishedTrackId = track.id
        let seqAtEnd = playSeq
        finishingTrackId = finishedTrackId
        player.beginBackgroundTransition()

        // 若下一集已预加载（或已离线下载），直接零等待秒切，同时在后台异步完成上一集听时上报
        if !repeatCurrent && hasReadyNextTrackForInstantAdvance() {
            flushVipListeningDebit(minSeconds: 15)
            finishingTrackId = nil
            moveInQueue(by: 1, automatic: true)
            return
        }

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.finishingTrackId == finishedTrackId { self.finishingTrackId = nil }
            }
            // 先完成上一集听时上报（返回精确新余额并刷新缓存），再无缝解析下一集
            await self.flushVipListeningDebitAsync(minSeconds: 15)
            guard self.playSeq == seqAtEnd, self.playingTrack?.id == finishedTrackId, !self.playbackResolving else {
                self.player.endBackgroundTransition()
                return
            }
            if repeatCurrent {
                self.startTrack(track, resumePositionMs: 0, resetRecovery: true)
            } else {
                self.moveInQueue(by: 1, automatic: true)
            }
        }
    }

    public func togglePlayback() {
        if playbackResolving {
            player.pause()
        } else if player.hasMedia() && player.lastError == nil {
            player.toggle()
        } else if let track = playingTrack {
            startTrack(track, resumePositionMs: progress.positionMs, resetRecovery: true)
        }
    }

    public func stopPlayback() {
        flushVipListeningDebit(minSeconds: 15)
        syncProgress(force: true)
        resetPlayback()
        container.savePlaySession(nil)
    }

    public func restoreBackup(_ data: Data) throws -> BackupImportResult {
        let result = try BackupManager(container: container).importData(data)
        resetPlayback()
        loadSettingsFromContainer()
        applyChannelPreferences()
        restoreSession()
        return result
    }

    private func resetPlayback() {
        cancelPlaybackRequest()
        invalidatePreload()
        clearSleepTimer()
        resetQueueTasks()
        player.stop()
        playingTrack = nil
        playingQuality = ""
        playingSourceProvider = .ximalaya
        currentTrackFailedProviders.removeAll()
        officialSkipSegment = nil
        outroSkippedTrackId = nil
        playingRequiresReward = false
        playingRewardAccountIdentity = nil
        playingMetadataDurationSec = 0
        pendingVipDebitSeconds = 0
        suspectedVoiceRiskControl = false
        queueAll = []
        queueIndex = 0
        queueAlbumId = ""
        queueAlbumTotal = 0
        progress.positionMs = 0
        progress.durationMs = 0
        progress.isPlaying = false
        playerOpen = false
    }

    public func nextTrack() {
        moveInQueue(by: 1)
    }

    public func previousTrack() {
        moveInQueue(by: -1)
    }

    private func moveInQueue(by direction: Int, automatic: Bool = false) {
        guard !queueAll.isEmpty else { player.endBackgroundTransition(); return }
        let base = pendingTrackId.flatMap { pending in queueAll.firstIndex { $0.id == pending } } ?? queueIndex
        let target = base + direction
        if queueAll.indices.contains(target) {
            startTrack(queueAll[target], resumePositionMs: 0)
            return
        }
        let forward = direction > 0
        guard forward ? hasMoreAlbumQueuePages : hasPreviousAlbumQueuePages else {
            player.endBackgroundTransition()
            if !forward { startTrack(queueAll[0], resumePositionMs: 0) }
            else if !automatic { showToast("已经是待播列表最后一集") }
            return
        }
        cancelPlaybackRequest()
        let seq = playSeq
        let anchor = queueAll[base].id
        let albumId = queueAlbumId
        let position = forward ? lastLoadedOfficialPosition + 1 : firstLoadedOfficialPosition - 1
        let page = (position - 1) / XmlyIdentifiers.albumPageSize + 1
        playbackResolving = true
        playbackTask = Task {
            if forward { await queueExpandTask?.value }
            guard seq == playSeq else { return }
            do {
                if !queueAll.contains(where: { $0.officialPosition == position }) {
                    let client = try container.client(container.activeAccount)
                    let result = try await client.album(albumId: albumId, page: page)
                    guard seq == playSeq else { return }
                    queueAlbumTotal = result.total
                    mergeAlbumTracksIntoQueue(result.tracks)
                }
                guard let index = queueAll.firstIndex(where: { $0.id == anchor }),
                      queueAll.indices.contains(index + direction),
                      queueAll[index + direction].officialPosition == position else {
                    throw XmlyError("queue_gap", "未找到相邻剧集，请稍后重试")
                }
                startTrack(queueAll[index + direction], resumePositionMs: 0)
            } catch {
                guard seq == playSeq else { return }
                playbackResolving = false
                player.endBackgroundTransition()
                showToast(error.localizedDescription)
            }
        }
    }

    public func seekTo(positionMs: Int64) {
        guard playingTrack != nil else { return }
        if player.hasMedia() {
            player.seekTo(positionMs: positionMs)
        } else {
            progress.positionMs = max(0, progress.durationMs > 0 ? min(positionMs, progress.durationMs) : positionMs)
        }
        saveCurrentSession()
    }

    public func skipBy(deltaMs: Int64) {
        seekTo(positionMs: progress.positionMs + deltaMs)
    }

    public func setSpeed(_ speed: Float) {
        let stepped = (speed / 0.05).rounded() * 0.05
        let clamped = max(0.5, min(3.0, stepped))
        playSpeed = clamped
        player.setSpeed(clamped)
        container.setPlaySpeed(clamped)
    }

    public func setVolume(_ volume: Float) {
        let clamped = max(0, min(1, volume))
        playVolume = clamped
        player.setVolume(clamped)
        container.setPlayVolume(clamped)
    }

    public func setQuality(_ quality: String) {
        qualitySetting = quality
        container.setPlaybackQuality(quality)
        invalidatePreload()
        showToast("已切换音质：\(Formatters.quality(quality))")
    }

    public func setEffect(preset: EffectPreset, strength: Int? = nil) {
        effectPreset = preset
        if let strength { effectStrength = max(0, min(100, strength)) }
        container.setEffect(preset: preset.rawValue, strength: effectStrength)
    }

    public func setSkipTrim(enabled: Bool, intro: Int? = nil, outro: Int? = nil, mode: String? = nil) {
        skipTrimEnabled = enabled
        if let intro { introSkipSeconds = max(0, min(AppContainer.maxSkipSeconds, intro)) }
        if let outro { outroSkipSeconds = max(0, min(AppContainer.maxSkipSeconds, outro)) }
        if let mode { skipTrimMode = (mode == "manual") ? "manual" : "smart" }
        container.setSkipTrim(enabled: skipTrimEnabled, intro: introSkipSeconds, outro: outroSkipSeconds, mode: skipTrimMode)
        invalidatePreload(keepResolvedCache: true)
    }

    private func effectiveIntroMs() -> Int64 {
        if skipTrimMode == "smart", let seg = officialSkipSegment, seg.effectiveHeadMs > 0 {
            return Int64(seg.effectiveHeadMs)
        }
        return Int64(introSkipSeconds) * 1000
    }

    private func effectiveOutroMs() -> Int64 {
        if skipTrimMode == "smart", let seg = officialSkipSegment, seg.effectiveTailMs > 0 {
            return Int64(seg.effectiveTailMs)
        }
        return Int64(outroSkipSeconds) * 1000
    }

    public func setSleepTimer(minutes: Int) {
        guard minutes > 0 else { cancelSleepTimer(); return }
        sleepRemainingTracks = 0
        sleepSelectedMinutes = minutes
        sleepDeadline = Date().addingTimeInterval(TimeInterval(minutes * 60))
        progress.sleepRemainingSeconds = minutes * 60
        showToast("将在 \(minutes) 分钟后暂停播放")
    }

    public func setSleepAtTrackEnd() {
        setSleepAfterTracks(1)
    }

    public func setSleepAfterTracks(_ count: Int) {
        guard count > 0 else { cancelSleepTimer(); return }
        sleepDeadline = nil
        sleepSelectedMinutes = 0
        progress.sleepRemainingSeconds = 0
        sleepRemainingTracks = count
        if count == 1 { invalidatePreload() }
        showToast(count == 1 ? "播完当前声音后暂停" : "播完 \(count) 集声音后暂停")
    }

    public func cancelSleepTimer() {
        clearSleepTimer()
        showToast("已关闭定时关闭")
    }

    private func clearSleepTimer() {
        sleepDeadline = nil
        sleepRemainingTracks = 0
        sleepSelectedMinutes = 0
        progress.sleepRemainingSeconds = 0
    }

    public func setDanmakuEnabled(_ enabled: Bool) {
        danmakuEnabled = enabled
        container.setDanmakuEnabled(enabled)
    }

    private func saveCurrentSession() {
        guard let track = playingTrack, player.currentMediaId == nil || player.currentMediaId == track.id else { return }
        container.savePlaySession(PlaySession(
            track: track,
            queue: queueAll.isEmpty ? [track] : queueAll,
            index: queueIndex,
            positionMs: progress.positionMs,
            quality: playingQuality,
            isAlbumQueue: !queueAlbumId.isEmpty
        ))
    }

    private func syncProgress(force: Bool) {
        guard !suspectedVoiceRiskControl else { return }
        guard let track = playingTrack, player.currentMediaId == track.id else { return }
        let sec = Double(progress.positionMs) / 1000.0
        guard sec >= 1 || force else { return }
        lastSyncAt = Date()

        _ = container.rememberPosition(track: track, positionSeconds: sec)
        refreshLocalPositions()

        // 备用源/RSS播放中或喜马拉雅账号处于风控冷却时，仅保存本地断点，不上报喜马拉雅云端历史
        guard signedIn,
              !track.isCustomStream,
              playingSourceProvider != .tingyou,
              playingSourceProvider != .rss,
              !container.isAccountInCooldown(container.activeAccount),
              !track.albumKey.isEmpty else { return }
        let startMs = trackStartedAtMs > 0 ? trackStartedAtMs : ServerClock.shared.now()
        let endMs = max(startMs, ServerClock.shared.now())
        let account = container.activeAccount
        Task.detached(priority: .utility) { [container] in
            guard let client = try? container.client(account) else { return }
            try? await XmlyHistory(client: client).sync(
                track: track,
                positionSeconds: sec,
                startedAtMs: startMs,
                endedAtMs: endMs
            )
        }
    }

    // MARK: - Comments & Danmaku

    private static func buildDanmakuEntries(from comments: [Comment]) -> [DanmakuEntry] {
        var seen: Set<String> = []
        var out: [DanmakuEntry] = []
        for c in comments {
            let collapsed = c.content
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            guard !collapsed.isEmpty else { continue }
            let trimmed = collapsed.count > 34 ? String(collapsed.prefix(34)) + "…" : collapsed
            if seen.insert(trimmed).inserted {
                out.append(DanmakuEntry(id: c.id, text: trimmed, highlighted: c.likes >= 20))
            }
            if out.count >= 20 { break }
        }
        return out
    }

    private func prefetchDanmaku(trackNumber: String) {
        guard !isInBackground else { return }
        if let cached = danmakuCache[trackNumber] {
            danmakuEntries = cached
            return
        }
        danmakuEntries = []
        Task {
            guard let client = try? container.client(container.activeAccount),
                  let page = try? await client.trackComments(number: trackNumber, page: 1, pageSize: 20) else { return }
            let entries = Self.buildDanmakuEntries(from: page.comments)
            danmakuCache[trackNumber] = entries
            if danmakuCache.count > 3, let firstKey = danmakuCache.keys.first {
                danmakuCache.removeValue(forKey: firstKey)
            }
            if playingTrack?.number == trackNumber && !isInBackground {
                danmakuEntries = entries
            }
        }
    }

    public func openComments() {
        guard let track = playingTrack else { return }
        if track.isCustomStream {
            showToast("自定义 URL / RSS 节目暂无社区评论")
            return
        }
        commentsOpen = true
        if commentsTrackNumber != track.number || comments.isEmpty {
            commentsTrackNumber = track.number
            comments = []
            commentsPage = 1
            commentsTotal = 0
            commentsHasMore = false
            commentsError = nil
            Task { await loadComments(reset: true) }
        }
    }

    public func loadMoreComments() {
        guard !commentsLoading, commentsHasMore else { return }
        Task { await loadComments(reset: false) }
    }

    public func retryComments() {
        Task { await loadComments(reset: comments.isEmpty) }
    }

    private func loadComments(reset: Bool) async {
        let targetTrack = commentsTrackNumber
        guard !targetTrack.isEmpty else { return }
        if reset { commentsGeneration += 1 }
        let gen = commentsGeneration
        commentsLoading = true
        commentsError = nil
        let page = reset ? 1 : (commentsPage + 1)
        do {
            let client = try container.client(container.activeAccount)
            let res = try await client.trackComments(number: targetTrack, page: page, pageSize: 20)
            guard gen == commentsGeneration, commentsTrackNumber == targetTrack else { return }
            if reset {
                comments = res.comments
                let entries = Self.buildDanmakuEntries(from: res.comments)
                danmakuCache[targetTrack] = entries
                if playingTrack?.number == targetTrack {
                    danmakuEntries = entries
                }
            } else {
                let ids = Set(comments.map { $0.id })
                comments.append(contentsOf: res.comments.filter { !ids.contains($0.id) })
            }
            commentsPage = res.page
            commentsTotal = res.total
            commentsHasMore = res.hasMore
        } catch is CancellationError {
            return
        } catch {
            guard gen == commentsGeneration, commentsTrackNumber == targetTrack else { return }
            commentsError = error.localizedDescription
        }
        if gen == commentsGeneration && commentsTrackNumber == targetTrack {
            commentsLoading = false
        }
    }

    // MARK: - Listening Library & Bookmarks

    public func setListeningTabOrder(_ order: [ListeningTabKey]) {
        listeningTabOrder = order
        container.setListeningTabOrder(order.map { $0.rawValue })
    }

    public func refreshListening() async {
        refreshBookmarks()
        refreshLocalPositions()
        guard signedIn else { return }
        listeningLoading = true
        do {
            let client = try container.client(container.activeAccount)
            let exp = XmlyExperience(client: client)
            let histClient = XmlyHistory(client: client)

            async let subReq = try? exp.subscriptions(page: 1, pageSize: 30)
            async let updReq = try? exp.updates(before: nil, pageSize: 30)
            async let favReq = try? exp.favorites(page: 1, pageSize: 30)
            async let hisReq = try? histClient.records()

            if let sub = await subReq {
                subscriptions = sub.items
                subscriptionsHasMore = sub.hasMore
                subscriptionsPage = 1
                Task { await fillSubscriptionTotals(for: sub.items) }
            }
            if let upd = await updReq {
                updates = upd.items
                updatesHasMore = upd.hasMore
                updatesNextTimeline = upd.nextTimeline
            }
            if let fav = await favReq {
                favorites = fav.items
                favoritesHasMore = fav.hasMore
                favoritesPage = 1
            }
            if let his = await hisReq {
                history = his
            }
        } catch {
            showToast(error.localizedDescription)
        }
        listeningLoading = false
    }

    private func fillSubscriptionTotals(for items: [SubscriptionItem]) async {
        guard let client = try? container.client(container.activeAccount) else { return }
        let targets = Array(items.filter { $0.album.total <= 0 && subscriptionTotals[$0.album.id] == nil }.prefix(24))
        guard !targets.isEmpty else { return }
        let fetched: [String: Int] = await withTaskGroup(of: (String, Int).self) { group in
            for item in targets {
                group.addTask {
                    let c = await client.albumTrackCount(albumId: item.album.id)
                    return (item.album.id, c)
                }
            }
            var map: [String: Int] = [:]
            for await (id, count) in group where count > 0 {
                map[id] = count
            }
            return map
        }
        if !fetched.isEmpty {
            var next = subscriptionTotals
            for (k, v) in fetched { next[k] = v }
            subscriptionTotals = next
        }
    }

    public func refreshHistory() async {
        refreshLocalPositions()
        guard signedIn, let client = try? container.client(container.activeAccount) else { return }
        if let his = try? await XmlyHistory(client: client).records() {
            history = his
        }
    }

    public func loadMoreSubscriptions() {
        guard signedIn, subscriptionsHasMore, !loadingMoreSubscriptions else { return }
        let accountAtStart = container.activeAccount
        loadingMoreSubscriptions = true
        Task {
            defer { loadingMoreSubscriptions = false }
            guard let client = try? container.client(accountAtStart) else { return }
            let next = subscriptionsPage + 1
            if let res = try? await XmlyExperience(client: client).subscriptions(page: next, pageSize: 30),
               container.activeAccount == accountAtStart {
                let ids = Set(subscriptions.map { $0.album.id })
                subscriptions.append(contentsOf: res.items.filter { !ids.contains($0.album.id) })
                subscriptionsHasMore = res.hasMore
                subscriptionsPage = next
            }
        }
    }

    public func loadMoreUpdates() {
        guard signedIn, updatesHasMore, !loadingMoreUpdates, let cursor = updatesNextTimeline else { return }
        let accountAtStart = container.activeAccount
        loadingMoreUpdates = true
        Task {
            defer { loadingMoreUpdates = false }
            guard let client = try? container.client(accountAtStart) else { return }
            if let res = try? await XmlyExperience(client: client).updates(before: cursor, pageSize: 30),
               container.activeAccount == accountAtStart {
                let ids = Set(updates.map { $0.id })
                updates.append(contentsOf: res.items.filter { !ids.contains($0.id) })
                updatesHasMore = res.hasMore
                updatesNextTimeline = res.nextTimeline
            }
        }
    }

    public func loadMoreFavorites() {
        guard signedIn, favoritesHasMore, !loadingMoreFavorites else { return }
        let accountAtStart = container.activeAccount
        loadingMoreFavorites = true
        Task {
            defer { loadingMoreFavorites = false }
            guard let client = try? container.client(accountAtStart) else { return }
            let next = favoritesPage + 1
            if let res = try? await XmlyExperience(client: client).favorites(page: next, pageSize: 30),
               container.activeAccount == accountAtStart {
                let ids = Set(favorites.map { $0.id })
                favorites.append(contentsOf: res.items.filter { !ids.contains($0.id) })
                favoritesHasMore = res.hasMore
                favoritesPage = next
            }
        }
    }

    public func setSubscribed(albumId: String, subscribed: Bool) {
        guard signedIn else { showToast("请先登录"); return }
        Task {
            do {
                let client = try container.client(container.activeAccount)
                try await XmlyExperience(client: client).setSubscribed(albumId: albumId, subscribed: subscribed)
                if !subscribed {
                    subscriptions.removeAll { $0.album.id == albumId }
                }
                showToast(subscribed ? "已订阅专辑" : "已取消订阅")
                if let sub = try? await XmlyExperience(client: client).subscriptions(page: 1, pageSize: 30) {
                    subscriptions = sub.items
                    subscriptionsHasMore = sub.hasMore
                    subscriptionsPage = 1
                }
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    public func toggleFavorite(_ track: Track) {
        let target = !favoriteTrackIds.contains(track.id)
        setFavorite(track, favorite: target)
    }

    public func setFavorite(_ track: Track, favorite: Bool) {
        guard signedIn else { showToast("请先登录"); return }
        Task {
            do {
                let client = try container.client(container.activeAccount)
                try await XmlyExperience(client: client).setFavorite(track: track, favorite: favorite)
                if favorite {
                    if !favorites.contains(where: { $0.id == track.id }) {
                        favorites.insert(track, at: 0)
                    }
                } else {
                    favorites.removeAll { $0.id == track.id }
                }
                showToast(favorite ? "已收藏声音" : "已取消收藏")
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    public func deleteHistoryRecords(_ records: [HistoryRecord]) {
        guard signedIn, !records.isEmpty else { return }
        Task {
            guard let client = try? container.client(container.activeAccount) else { return }
            let histApi = XmlyHistory(client: client)
            var deletedIds: Set<String> = []
            for rec in records {
                if (try? await histApi.delete(record: rec)) != nil {
                    deletedIds.insert(rec.id)
                }
            }
            history.removeAll { deletedIds.contains($0.id) }
            showToast("已删除 \(deletedIds.count) 条历史记录")
        }
    }

    public func refreshBookmarks() {
        bookmarks = container.bookmarks()
    }

    public func saveCurrentBookmark() {
        guard let track = playingTrack else { return }
        let pos = progress.positionMs
        bookmarks = container.addBookmark(track: track, positionMs: pos)
        showToast("已保存书签：\(Formatters.durationMs(pos))")
    }

    public func removeBookmark(trackId: String) {
        bookmarks = container.removeBookmark(trackId: trackId)
    }

    private func refreshLocalPositions() {
        var map: [String: [PlayPosition]] = [:]
        for p in container.positions() {
            map[p.albumKey, default: []].append(p)
        }
        localPositions = map
    }

    // MARK: - Accounts, Login, Quota & Social

    public func refreshAccounts() {
        accounts = container.accounts()
        signedIn = container.activeAccount != nil && !accounts.isEmpty
        if claimAccount != container.activeAccount {
            lastClaimCheck = nil
            if container.activeAccount == nil { claimAccount = nil }
            if autoClaimTask != nil { requestAutoClaim() }
        }
    }

    public func signInWithCookie(_ raw: String) async throws {
        _ = try await container.signIn(rawInput: raw)
        container.sourceRouter.health.recordSuccess(.ximalaya)
        refreshSourceHealth()
        refreshAccounts()
        showToast("登录成功")
        await refreshListening()
        await loadHome()
    }

    public func sendSms(mobile: String, geetest: [String: String]) async throws -> String {
        try await loginService.sendSms(mobile: mobile, geetest: geetest)
    }

    public func verifySms(challengeId: String, code: String, makePrimary: Bool) async throws {
        let result = try await loginService.verifySms(challengeId: challengeId, code: code)
        _ = try await container.signIn(result: result, makePrimary: makePrimary)
        container.sourceRouter.health.recordSuccess(.ximalaya)
        refreshSourceHealth()
        refreshAccounts()
        showToast("短信登录成功")
        await refreshListening()
        await loadHome()
        await syncProfiles(manual: false)
    }

    public func cancelSmsLogin() {
        Task { await loginService.clear() }
    }

    public func copyCookie(identity: String) {
        do {
            let cookie = try container.exportCookie(identity: identity)
            UIPasteboard.general.string = cookie
            showToast("Cookie 已复制到剪贴板")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func switchAccount(identity: String) {
        flushVipListeningDebit(minSeconds: 15)
        do {
            try container.switchAccount(identity: identity)
            container.sourceRouter.health.recordSuccess(.ximalaya)
            invalidatePreload()
            refreshSourceHealth()
            updates = []
            subscriptions = []
            subscriptionTotals = [:]
            history = []
            favorites = []
            refreshAccounts()
            refreshBookmarks()
            refreshLocalPositions()
            showToast("已切换账号")
            Task {
                await refreshListening()
                await loadHome()
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func setPrimaryAccount(identity: String) {
        do {
            try container.setPrimaryAccount(identity: identity)
            refreshAccounts()
            showToast("已设为主账号")
            Task { await refreshListening() }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func renameAccount(identity: String, nickname: String) {
        container.renameAccount(identity: identity, nickname: nickname)
        refreshAccounts()
    }

    public func removeAccount(identity: String) {
        if playingRewardAccountIdentity == identity {
            flushVipListeningDebit(minSeconds: 15)
            playingRequiresReward = false
            playingRewardAccountIdentity = nil
        }
        container.removeAccount(identity: identity)
        invalidatePreload()
        refreshAccounts()
        if !signedIn {
            updates = []
            subscriptions = []
            subscriptionTotals = [:]
            history = []
            favorites = []
            bookmarks = []
        }
        showToast("已移除账号")
    }

    public func signOutCurrent() {
        flushVipListeningDebit(minSeconds: 15)
        playingRequiresReward = false
        playingRewardAccountIdentity = nil
        container.signOut(identity: container.activeAccount)
        invalidatePreload()
        refreshAccounts()
        updates = []
        subscriptions = []
        subscriptionTotals = [:]
        history = []
        favorites = []
        bookmarks = []
        showToast("已退出当前账号")
    }

    public func syncProfiles(manual: Bool) async {
        var ok = 0
        for acc in accounts {
            if (try? await container.refreshProfile(identity: acc.identity)) != nil {
                ok += 1
            }
        }
        refreshAccounts()
        if manual {
            showToast(ok > 0 ? "已同步 \(ok) 个账号资料" : "资料同步未返回更新")
        }
    }

    public func queryQuota(identity: String) {
        guard !quotaBusy else { return }
        quotaBusy = true
        Task {
            do {
                let q = try await container.refreshQuota(identity: identity)
                refreshAccounts()
                showToast("本机剩余听时：\(Formatters.listeningTime(q.remainingSeconds))")
            } catch {
                refreshAccounts()
                showToast(error.localizedDescription)
            }
            quotaBusy = false
        }
    }

    public func claimOnce(identity: String) {
        guard !quotaBusy else { return }
        quotaBusy = true
        Task {
            do {
                let q = try await container.claimOnce(identity: identity)
                refreshAccounts()
                showToast("领取成功，当前听时：\(Formatters.listeningTime(q.remainingSeconds))")
            } catch {
                refreshAccounts()
                showToast(error.localizedDescription)
            }
            quotaBusy = false
        }
    }

    public func resumeRewards(identity: String) {
        guard accounts.contains(where: { $0.identity == identity && $0.paused }) else { return }
        container.resumeRewards(identity: identity)
        container.sourceRouter.health.recordSuccess(.ximalaya)
        refreshSourceHealth()
        refreshAccounts()
        showToast("已恢复自动领听时")
        if identity == container.activeAccount && claimPass == nil { requestAutoClaim(force: true) }
    }

    public func setAutoClaim(_ enabled: Bool) {
        guard enabled != autoClaim else { return }
        autoClaim = enabled
        container.setAutoClaim(enabled)
        if enabled {
            if claimPass == nil || claimAccount != container.activeAccount { requestAutoClaim(force: true) }
        } else {
            claimRequested = false
        }
    }

    public func loadRewardDiagnostics(identity: String) async {
        guard !quotaBusy else { return }
        quotaBusy = true
        do {
            let client = try container.client(identity)
            let rewards = XmlyRewards(client: client)
            async let taskBundleReq = try? rewards.tiersAndDiagnostics()
            async let quotaDiagReq = try? client.quotaDiagnostics()
            let bundle = await taskBundleReq
            rewardTiers = bundle?.tiers ?? []
            let qd = (await quotaDiagReq) ?? ""
            let td = bundle?.diagnostics ?? ""
            rewardDiagnostics = [qd, td].filter { !$0.isEmpty }.joined(separator: "\n\n---\n\n")
        } catch {
            rewardDiagnostics = error.localizedDescription
        }
        quotaBusy = false
    }

    public func openSocial(kind: String) {
        socialSheetKind = kind
        socialUsers = []
        if kind == "following" || kind == "fans" {
            guard let uid = currentAccount?.uid, !uid.isEmpty else { return }
            socialLoading = true
            Task {
                if let client = try? container.client(container.activeAccount) {
                    let exp = XmlyExperience(client: client)
                    socialUsers = (kind == "following")
                        ? ((try? await exp.following(uid: uid)) ?? [])
                        : ((try? await exp.fans(uid: uid)) ?? [])
                }
                socialLoading = false
            }
        }
    }

    // MARK: - Appearance & Downloads

    public func setThemeMode(_ mode: String) {
        themeMode = mode
        container.setThemeMode(mode)
    }

    public func setOledBlack(_ enabled: Bool) {
        oledBlack = enabled
        container.setOledBlack(enabled)
    }

    public func setSeedColor(_ argb: UInt32) {
        seedColor = argb
        container.setSeedColor(argb)
    }

    public func downloadTracks(_ tracks: [Track], quality: String? = nil) {
        container.downloads.enqueue(tracks, quality: quality)
        showToast("已加入下载队列（\(tracks.count) 集）")
    }

    public func hasLocalDownload(_ trackId: String) -> Bool {
        downloads.contains { $0.id == trackId && $0.state == .done }
    }

    public func downloadTask(for trackId: String) -> DownloadTaskItem? {
        downloads.first { $0.id == trackId }
    }
}
