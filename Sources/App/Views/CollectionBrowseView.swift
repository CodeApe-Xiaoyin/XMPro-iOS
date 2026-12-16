import SwiftUI
import UIKit

// MARK: - Verified Ximalaya Category Presets (Zero Empty Feeds)

public struct BoundCategoryOption: Identifiable, Hashable {
    public let id: String
    public let label: String
    public let categoryId: Int
    public let subcategory: String?

    public static let allOptions: [BoundCategoryOption] = [
        BoundCategoryOption(id: "all", label: "所有类别", categoryId: 3, subcategory: nil),
        BoundCategoryOption(id: "fantasy", label: "玄幻奇幻", categoryId: 3, subcategory: "幻想"),
        BoundCategoryOption(id: "wuxia", label: "武侠仙侠", categoryId: 3, subcategory: "武侠"),
        BoundCategoryOption(id: "suspense", label: "悬疑推理", categoryId: 3, subcategory: "悬疑"),
        BoundCategoryOption(id: "urban", label: "都市现代", categoryId: 3, subcategory: "都市"),
        BoundCategoryOption(id: "romance", label: "言情古风", categoryId: 3, subcategory: "言情"),
        BoundCategoryOption(id: "crosstalk", label: "相声评书", categoryId: 12, subcategory: nil),
        BoundCategoryOption(id: "history", label: "历史人文", categoryId: 9, subcategory: nil),
        BoundCategoryOption(id: "business", label: "商业财经", categoryId: 8, subcategory: nil),
        BoundCategoryOption(id: "drama", label: "广播剧", categoryId: 15, subcategory: nil),
        BoundCategoryOption(id: "sleep", label: "助眠音乐", categoryId: 2, subcategory: "轻音乐"),
        BoundCategoryOption(id: "comedy", label: "搞笑娱乐", categoryId: 4, subcategory: nil),
        BoundCategoryOption(id: "growth", label: "个人成长", categoryId: 13, subcategory: nil),
        BoundCategoryOption(id: "kids", label: "儿童故事", categoryId: 6, subcategory: nil),
        BoundCategoryOption(id: "language", label: "外语学习", categoryId: 5, subcategory: nil),
    ]
}

// MARK: - Apple Podcasts Category Landing Theme & Live-Verified Subcategories

private struct CategoryHubTheme {
    let primary: Color
    let secondary: Color
    let cardFill: Color
    let icon: String
    /// Apple Podcasts 在高亮绿/亮黄卡片上使用深色字 + 同色系深声波，在深紫/深红/靛蓝上使用纯白字 + 柔白声波
    let useDarkCardInk: Bool
}

private struct CategoryHubSubCard: Identifiable, Hashable {
    let id: String
    let title: String
    let categoryId: Int
    let subcategory: String?
    let sort: Int

    init(title: String, categoryId: Int, subcategory: String?, sort: Int = 1) {
        self.id = "\(categoryId):\(subcategory ?? "all"):\(title)"
        self.title = title
        self.categoryId = categoryId
        self.subcategory = subcategory
        self.sort = sort
    }
}

private enum CategoryHubCatalog {
    static func theme(for spec: CollectionRouteSpec) -> CategoryHubTheme {
        if let p = spec.themePrimaryArgb, let s = spec.themeSecondaryArgb {
            let isBrightCard = (p == 0xFF00B82B || p == 0xFFF59E0B)
            return CategoryHubTheme(
                primary: Color(argb: p),
                secondary: Color(argb: s),
                cardFill: Color(argb: p),
                icon: spec.themeIcon ?? defaultIcon(categoryId: spec.categoryId, subcategory: spec.subcategory),
                useDarkCardInk: isBrightCard
            )
        }
        switch (spec.categoryId, spec.subcategory) {
        case (3, "幻想"):
            return CategoryHubTheme(primary: Color(argb: 0xFF8C2CF8), secondary: Color(argb: 0xFF5B14C5), cardFill: Color(argb: 0xFF8C2CF8), icon: "sparkles", useDarkCardInk: false)
        case (3, "武侠"):
            return CategoryHubTheme(primary: Color(argb: 0xFFFF6B35), secondary: Color(argb: 0xFFD92D20), cardFill: Color(argb: 0xFFFF6B35), icon: "flame.fill", useDarkCardInk: false)
        case (3, "悬疑"):
            return CategoryHubTheme(primary: Color(argb: 0xFFE11D48), secondary: Color(argb: 0xFF9F1239), cardFill: Color(argb: 0xFFE11D48), icon: "eye.fill", useDarkCardInk: false)
        case (3, "都市"):
            return CategoryHubTheme(primary: Color(argb: 0xFF2563EB), secondary: Color(argb: 0xFF1D4ED8), cardFill: Color(argb: 0xFF2563EB), icon: "building.2.fill", useDarkCardInk: false)
        case (3, "言情"):
            return CategoryHubTheme(primary: Color(argb: 0xFFF43F8B), secondary: Color(argb: 0xFFBE185D), cardFill: Color(argb: 0xFFF43F8B), icon: "heart.fill", useDarkCardInk: false)
        case (3, "历史"):
            return CategoryHubTheme(primary: Color(argb: 0xFF5856D6), secondary: Color(argb: 0xFF342EA3), cardFill: Color(argb: 0xFF5856D6), icon: "building.columns.fill", useDarkCardInk: false)
        case (3, _):
            return CategoryHubTheme(primary: Color(argb: 0xFFFF5B37), secondary: Color(argb: 0xFFD93226), cardFill: Color(argb: 0xFFFF5B37), icon: "book.closed.fill", useDarkCardInk: false)
        case (12, _):
            return CategoryHubTheme(primary: Color(argb: 0xFFF59E0B), secondary: Color(argb: 0xFFC96A04), cardFill: Color(argb: 0xFFF59E0B), icon: "theatermasks.fill", useDarkCardInk: true)
        case (9, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF5856D6), secondary: Color(argb: 0xFF342EA3), cardFill: Color(argb: 0xFF5856D6), icon: "building.columns.fill", useDarkCardInk: false)
        case (8, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF00B82B), secondary: Color(argb: 0xFF008F1F), cardFill: Color(argb: 0xFF00B82B), icon: "chart.bar.fill", useDarkCardInk: true)
        case (2, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF0EA5E9), secondary: Color(argb: 0xFF0369A1), cardFill: Color(argb: 0xFF0EA5E9), icon: "moon.stars.fill", useDarkCardInk: false)
        case (15, _):
            return CategoryHubTheme(primary: Color(argb: 0xFFE0249A), secondary: Color(argb: 0xFFA2146E), cardFill: Color(argb: 0xFFE0249A), icon: "waveform.circle.fill", useDarkCardInk: false)
        case (6, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF10B981), secondary: Color(argb: 0xFF047857), cardFill: Color(argb: 0xFF10B981), icon: "face.smiling.fill", useDarkCardInk: false)
        case (4, _):
            return CategoryHubTheme(primary: Color(argb: 0xFFF97316), secondary: Color(argb: 0xFFC2410C), cardFill: Color(argb: 0xFFF97316), icon: "face.smiling.inverse", useDarkCardInk: false)
        case (13, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF0D9488), secondary: Color(argb: 0xFF115E59), cardFill: Color(argb: 0xFF0D9488), icon: "brain.head.profile", useDarkCardInk: false)
        case (5, _):
            return CategoryHubTheme(primary: Color(argb: 0xFF2563EB), secondary: Color(argb: 0xFF1E40AF), cardFill: Color(argb: 0xFF2563EB), icon: "globe.asia.australia.fill", useDarkCardInk: false)
        default:
            return CategoryHubTheme(primary: Color(argb: 0xFF8C2CF8), secondary: Color(argb: 0xFF5B14C5), cardFill: Color(argb: 0xFF8C2CF8), icon: "headphones", useDarkCardInk: false)
        }
    }

    private static func defaultIcon(categoryId: Int, subcategory: String?) -> String {
        switch (categoryId, subcategory) {
        case (3, "幻想"): return "sparkles"
        case (3, "武侠"): return "flame.fill"
        case (3, "悬疑"): return "eye.fill"
        case (3, "都市"): return "building.2.fill"
        case (3, "言情"): return "heart.fill"
        case (3, "历史"): return "building.columns.fill"
        case (3, _): return "book.closed.fill"
        case (12, _): return "theatermasks.fill"
        case (9, _): return "building.columns.fill"
        case (8, _): return "chart.bar.fill"
        case (2, _): return "moon.stars.fill"
        case (15, _): return "waveform.circle.fill"
        case (6, _): return "face.smiling.fill"
        case (4, _): return "face.smiling.inverse"
        case (13, _): return "brain.head.profile"
        case (5, _): return "globe.asia.australia.fill"
        default: return "headphones"
        }
    }

    /// 100% 实测有内容的喜马拉雅子分类与关联专题映射（零空页面）
    static func subcards(for spec: CollectionRouteSpec) -> [CategoryHubSubCard] {
        switch (spec.categoryId, spec.subcategory) {
        case (3, nil): // 有声小说
            return [
                CategoryHubSubCard(title: "悬疑推理", categoryId: 3, subcategory: "悬疑"),
                CategoryHubSubCard(title: "都市现代", categoryId: 3, subcategory: "都市"),
                CategoryHubSubCard(title: "武侠仙侠", categoryId: 3, subcategory: "武侠"),
                CategoryHubSubCard(title: "言情古风", categoryId: 3, subcategory: "言情"),
                CategoryHubSubCard(title: "玄幻奇幻", categoryId: 3, subcategory: "幻想"),
                CategoryHubSubCard(title: "历史演义", categoryId: 3, subcategory: "历史"),
                CategoryHubSubCard(title: "经典文学", categoryId: 3, subcategory: "文学"),
                CategoryHubSubCard(title: "生活故事", categoryId: 3, subcategory: "生活"),
            ]
        case (3, "幻想"): // 玄幻奇幻
            return [
                CategoryHubSubCard(title: "武侠仙侠", categoryId: 3, subcategory: "武侠"),
                CategoryHubSubCard(title: "仙侠剧场", categoryId: 15, subcategory: "仙侠"),
                CategoryHubSubCard(title: "奇幻剧场", categoryId: 15, subcategory: "奇幻"),
                CategoryHubSubCard(title: "架空世界", categoryId: 15, subcategory: "架空"),
                CategoryHubSubCard(title: "科幻剧场", categoryId: 15, subcategory: "科幻"),
                CategoryHubSubCard(title: "都市异能", categoryId: 3, subcategory: "都市"),
            ]
        case (3, "武侠"): // 武侠仙侠
            return [
                CategoryHubSubCard(title: "玄幻奇幻", categoryId: 3, subcategory: "幻想"),
                CategoryHubSubCard(title: "仙侠剧场", categoryId: 15, subcategory: "仙侠"),
                CategoryHubSubCard(title: "武侠剧场", categoryId: 15, subcategory: "武侠"),
                CategoryHubSubCard(title: "评书江湖", categoryId: 12, subcategory: "评书"),
                CategoryHubSubCard(title: "架空世界", categoryId: 15, subcategory: "架空"),
                CategoryHubSubCard(title: "历史演义", categoryId: 3, subcategory: "历史"),
            ]
        case (3, "悬疑"): // 悬疑推理
            return [
                CategoryHubSubCard(title: "悬疑剧场", categoryId: 15, subcategory: "悬疑"),
                CategoryHubSubCard(title: "烧脑推理", categoryId: 15, subcategory: "推理"),
                CategoryHubSubCard(title: "奇闻怪谈", categoryId: 4, subcategory: "奇闻怪谈"),
                CategoryHubSubCard(title: "灵异志怪", categoryId: 4, subcategory: "灵异"),
                CategoryHubSubCard(title: "都市悬疑", categoryId: 3, subcategory: "都市"),
                CategoryHubSubCard(title: "经典文学", categoryId: 3, subcategory: "文学"),
            ]
        case (3, "都市"): // 都市现代
            return [
                CategoryHubSubCard(title: "都市剧场", categoryId: 15, subcategory: "都市"),
                CategoryHubSubCard(title: "职场进阶", categoryId: 13, subcategory: "职场"),
                CategoryHubSubCard(title: "生活故事", categoryId: 3, subcategory: "生活"),
                CategoryHubSubCard(title: "言情甜宠", categoryId: 3, subcategory: "言情"),
                CategoryHubSubCard(title: "悬疑探案", categoryId: 3, subcategory: "悬疑"),
                CategoryHubSubCard(title: "经典文学", categoryId: 3, subcategory: "文学"),
            ]
        case (3, "言情"): // 言情古风
            return [
                CategoryHubSubCard(title: "古风架空", categoryId: 15, subcategory: "架空"),
                CategoryHubSubCard(title: "仙侠情缘", categoryId: 15, subcategory: "仙侠"),
                CategoryHubSubCard(title: "都市剧场", categoryId: 15, subcategory: "都市"),
                CategoryHubSubCard(title: "校园青春", categoryId: 15, subcategory: "校园"),
                CategoryHubSubCard(title: "经典文学", categoryId: 3, subcategory: "文学"),
            ]
        case (12, _): // 相声评书
            return [
                CategoryHubSubCard(title: "评书", categoryId: 12, subcategory: "评书"),
                CategoryHubSubCard(title: "相声", categoryId: 12, subcategory: "相声"),
                CategoryHubSubCard(title: "德云社", categoryId: 12, subcategory: "德云社"),
                CategoryHubSubCard(title: "郭德纲", categoryId: 12, subcategory: "郭德纲"),
                CategoryHubSubCard(title: "小品", categoryId: 12, subcategory: "小品"),
                CategoryHubSubCard(title: "单口相声", categoryId: 12, subcategory: "单口相声"),
                CategoryHubSubCard(title: "单田芳", categoryId: 12, subcategory: "单田芳"),
                CategoryHubSubCard(title: "岳云鹏", categoryId: 12, subcategory: "岳云鹏"),
            ]
        case (9, _), (3, "历史"): // 历史人文
            return [
                CategoryHubSubCard(title: "中国史", categoryId: 9, subcategory: "中国史"),
                CategoryHubSubCard(title: "世界史", categoryId: 9, subcategory: "世界史"),
                CategoryHubSubCard(title: "百家讲坛", categoryId: 9, subcategory: "百家讲坛"),
                CategoryHubSubCard(title: "军事", categoryId: 9, subcategory: "军事"),
                CategoryHubSubCard(title: "战争", categoryId: 9, subcategory: "战争"),
                CategoryHubSubCard(title: "人物传记", categoryId: 9, subcategory: "传记"),
                CategoryHubSubCard(title: "野史秘闻", categoryId: 9, subcategory: "野史"),
                CategoryHubSubCard(title: "历史纪实", categoryId: 9, subcategory: "纪实"),
            ]
        case (8, _): // 商业财经
            return [
                CategoryHubSubCard(title: "股票", categoryId: 8, subcategory: "股票"),
                CategoryHubSubCard(title: "基金", categoryId: 8, subcategory: "基金"),
                CategoryHubSubCard(title: "创业", categoryId: 8, subcategory: "创业"),
                CategoryHubSubCard(title: "投资", categoryId: 8, subcategory: "投资"),
                CategoryHubSubCard(title: "理财", categoryId: 8, subcategory: "理财"),
                CategoryHubSubCard(title: "期货", categoryId: 8, subcategory: "期货"),
                CategoryHubSubCard(title: "房产", categoryId: 8, subcategory: "房产"),
            ]
        case (2, _): // 助眠音乐
            return [
                CategoryHubSubCard(title: "轻音乐", categoryId: 2, subcategory: "轻音乐"),
                CategoryHubSubCard(title: "古典音乐", categoryId: 2, subcategory: "古典"),
                CategoryHubSubCard(title: "流行音乐", categoryId: 2, subcategory: "流行"),
                CategoryHubSubCard(title: "民谣", categoryId: 2, subcategory: "民谣"),
                CategoryHubSubCard(title: "爵士", categoryId: 2, subcategory: "爵士"),
                CategoryHubSubCard(title: "新世纪", categoryId: 2, subcategory: "新世纪"),
            ]
        case (15, _): // 广播剧
            return [
                CategoryHubSubCard(title: "悬疑", categoryId: 15, subcategory: "悬疑"),
                CategoryHubSubCard(title: "都市", categoryId: 15, subcategory: "都市"),
                CategoryHubSubCard(title: "仙侠", categoryId: 15, subcategory: "仙侠"),
                CategoryHubSubCard(title: "奇幻", categoryId: 15, subcategory: "奇幻"),
                CategoryHubSubCard(title: "架空", categoryId: 15, subcategory: "架空"),
                CategoryHubSubCard(title: "武侠", categoryId: 15, subcategory: "武侠"),
                CategoryHubSubCard(title: "科幻", categoryId: 15, subcategory: "科幻"),
                CategoryHubSubCard(title: "校园", categoryId: 15, subcategory: "校园"),
            ]
        case (6, _): // 儿童故事
            return [
                CategoryHubSubCard(title: "儿童文学", categoryId: 6, subcategory: "儿童文学"),
                CategoryHubSubCard(title: "睡前故事", categoryId: 6, subcategory: "故事"),
                CategoryHubSubCard(title: "科普百科", categoryId: 6, subcategory: "科普百科"),
                CategoryHubSubCard(title: "儿歌", categoryId: 6, subcategory: "儿歌"),
                CategoryHubSubCard(title: "少儿国学", categoryId: 6, subcategory: "少儿国学"),
                CategoryHubSubCard(title: "儿童教育", categoryId: 6, subcategory: "儿童教育"),
                CategoryHubSubCard(title: "动画故事", categoryId: 6, subcategory: "动画"),
            ]
        case (4, _): // 搞笑娱乐
            return [
                CategoryHubSubCard(title: "脱口秀", categoryId: 4, subcategory: "脱口秀"),
                CategoryHubSubCard(title: "搞笑", categoryId: 4, subcategory: "搞笑"),
                CategoryHubSubCard(title: "吐槽", categoryId: 4, subcategory: "吐槽"),
                CategoryHubSubCard(title: "奇闻怪谈", categoryId: 4, subcategory: "奇闻怪谈"),
            ]
        case (13, _): // 个人成长
            return [
                CategoryHubSubCard(title: "心理", categoryId: 13, subcategory: "心理"),
                CategoryHubSubCard(title: "沟通表达", categoryId: 13, subcategory: "沟通表达"),
                CategoryHubSubCard(title: "管理", categoryId: 13, subcategory: "管理"),
                CategoryHubSubCard(title: "职场", categoryId: 13, subcategory: "职场"),
                CategoryHubSubCard(title: "创业", categoryId: 13, subcategory: "创业"),
            ]
        case (5, _): // 外语学习
            return [
                CategoryHubSubCard(title: "英语", categoryId: 5, subcategory: "英语"),
                CategoryHubSubCard(title: "口语", categoryId: 5, subcategory: "口语"),
                CategoryHubSubCard(title: "日语", categoryId: 5, subcategory: "日语"),
                CategoryHubSubCard(title: "韩语", categoryId: 5, subcategory: "韩语"),
                CategoryHubSubCard(title: "法语", categoryId: 5, subcategory: "法语"),
                CategoryHubSubCard(title: "俄语", categoryId: 5, subcategory: "俄语"),
            ]
        default:
            return [
                CategoryHubSubCard(title: "悬疑推理", categoryId: 3, subcategory: "悬疑"),
                CategoryHubSubCard(title: "都市现代", categoryId: 3, subcategory: "都市"),
                CategoryHubSubCard(title: "武侠仙侠", categoryId: 3, subcategory: "武侠"),
                CategoryHubSubCard(title: "历史人文", categoryId: 9, subcategory: nil),
            ]
        }
    }
}

// MARK: - Apple Podcasts Concentric Broadcast Arcs Glyph ("(( 生命科学 ))")

private struct BroadcastArcsGlyph: View {
    enum Side {
        case leading
        case trailing
    }

    let side: Side
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let midY = h * 0.5

            // Inner arc (closer to title) & outer arc (taller, softer opacity)
            var inner = Path()
            var outer = Path()

            if side == .leading {
                inner.move(to: CGPoint(x: w - 1, y: midY - 14))
                inner.addQuadCurve(
                    to: CGPoint(x: w - 1, y: midY + 14),
                    control: CGPoint(x: w - 8.5, y: midY)
                )

                outer.move(to: CGPoint(x: w - 7, y: midY - 22))
                outer.addQuadCurve(
                    to: CGPoint(x: w - 7, y: midY + 22),
                    control: CGPoint(x: 0.5, y: midY)
                )
            } else {
                inner.move(to: CGPoint(x: 1, y: midY - 14))
                inner.addQuadCurve(
                    to: CGPoint(x: 1, y: midY + 14),
                    control: CGPoint(x: 8.5, y: midY)
                )

                outer.move(to: CGPoint(x: 7, y: midY - 22))
                outer.addQuadCurve(
                    to: CGPoint(x: 7, y: midY + 22),
                    control: CGPoint(x: w - 0.5, y: midY)
                )
            }

            let style = StrokeStyle(lineWidth: 1.5, lineCap: .round)
            ctx.stroke(inner, with: .color(color), style: style)
            ctx.stroke(outer, with: .color(color.opacity(0.68)), style: style)
        }
        .frame(width: 15, height: 48)
        .accessibilityHidden(true)
    }
}

// MARK: - Category Hub Concurrent Loader

@MainActor
private final class CategoryHubLoader: ObservableObject {
    @Published var rankingAlbums: [Album] = []
    @Published var featuredAlbums: [Album] = []
    @Published var newestAlbums: [Album] = []
    @Published var stats: [String: HomeAlbumStats] = [:]
    @Published var loading: Bool = false
    @Published var error: String?

    private let spec: CollectionRouteSpec
    private var loadSeq: Int = 0
    private var hasLoadedOnce: Bool = false

    init(spec: CollectionRouteSpec) {
        self.spec = spec
    }

    func loadIfNeeded(vm: MainViewModel) async {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await reload(vm: vm)
    }

    func reload(vm: MainViewModel) async {
        loadSeq += 1
        let seq = loadSeq
        loading = true
        error = nil

        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let exp = XmlyExperience(client: client)
            let cid = spec.categoryId
            let sub = spec.subcategory

            // Concurrent 3-shelf fetch: 热门节目排行 (sort=1), 精选 (sort=0), 最新上架 (sort=2)
            async let hotTask = exp.categoryAlbums(categoryId: cid, subcategory: sub, sort: 1, page: 1, pageSize: 12)
            async let featuredTask: CategoryAlbumPage? = try? await exp.categoryAlbums(categoryId: cid, subcategory: sub, sort: 0, page: 1, pageSize: 14)
            async let newestTask: CategoryAlbumPage? = try? await exp.categoryAlbums(categoryId: cid, subcategory: sub, sort: 2, page: 1, pageSize: 12)

            let hotRes = try await hotTask
            let featuredRes = await featuredTask
            let newestRes = await newestTask

            guard seq == loadSeq else { return }

            var mergedStats = hotRes.stats
            if let fStats = featuredRes?.stats {
                for (k, v) in fStats { mergedStats[k] = v }
            }
            if let nStats = newestRes?.stats {
                for (k, v) in nStats { mergedStats[k] = v }
            }

            rankingAlbums = hotRes.albums

            // Deduplicate top-3 ranking covers from 精选 when ample results exist so 精选 feels fresh
            let rawFeatured = featuredRes?.albums ?? []
            if rawFeatured.count > 6 {
                let topHotIds = Set(hotRes.albums.prefix(3).map(\.id))
                let fresh = rawFeatured.filter { !topHotIds.contains($0.id) }
                featuredAlbums = fresh.count >= 4 ? fresh : rawFeatured
            } else if !rawFeatured.isEmpty {
                featuredAlbums = rawFeatured
            } else {
                featuredAlbums = Array(hotRes.albums.dropFirst(4))
            }

            newestAlbums = newestRes?.albums ?? []
            stats = mergedStats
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
}

// MARK: - Unified Entry Point Router

public struct CollectionBrowseView: View {
    @ObservedObject var vm: MainViewModel
    public let spec: CollectionRouteSpec

    public init(vm: MainViewModel, spec: CollectionRouteSpec) {
        self.vm = vm
        self.spec = spec
    }

    public var body: some View {
        if spec.mode == .categoryHub {
            CategoryHubView(vm: vm, spec: spec)
        } else {
            CollectionGridBrowseView(vm: vm, spec: spec)
        }
    }
}

// MARK: - Apple Podcasts Colored-Banner Category Landing Page (Mode: .categoryHub)

private struct CategoryHubView: View {
    @ObservedObject var vm: MainViewModel
    let spec: CollectionRouteSpec

    @StateObject private var loader: CategoryHubLoader
    @Environment(\.palette) private var palette

    private var theme: CategoryHubTheme {
        CategoryHubCatalog.theme(for: spec)
    }

    private var subcards: [CategoryHubSubCard] {
        CategoryHubCatalog.subcards(for: spec)
    }

    init(vm: MainViewModel, spec: CollectionRouteSpec) {
        self.vm = vm
        self.spec = spec
        self._loader = StateObject(wrappedValue: CategoryHubLoader(spec: spec))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                heroBanner

                if let err = loader.error {
                    HStack {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Spacer()
                        Button("重试") {
                            Task { await loader.reload(vm: vm) }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.primary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
                    .padding(.horizontal, 16)
                }

                // Section 1: 热门节目排行 ›（带 1、2、3 名次的大封面横向轮播）
                topShowsCarouselSection

                // Section 2: 更多<分类名>内容（同主题色声波弧线子分类大卡片）
                if !subcards.isEmpty {
                    moreSubcategoriesSection
                }

                // Section 3: 精选 ›
                if !loader.featuredAlbums.isEmpty || loader.loading {
                    curatedCarouselSection(
                        title: "精选",
                        albums: loader.featuredAlbums,
                        destinationSpec: CollectionRouteSpec(
                            title: "\(spec.title) · 精选",
                            subtitle: spec.subtitle,
                            mode: .grid,
                            categoryId: spec.categoryId,
                            subcategory: spec.subcategory,
                            sort: 0,
                            highScoreFirst: true
                        )
                    )
                }

                // Section 4: 最新上架 ›
                if !loader.newestAlbums.isEmpty {
                    curatedCarouselSection(
                        title: "最新上架",
                        albums: loader.newestAlbums,
                        destinationSpec: CollectionRouteSpec(
                            title: "\(spec.title) · 最新上架",
                            subtitle: spec.subtitle,
                            mode: .grid,
                            categoryId: spec.categoryId,
                            subcategory: spec.subcategory,
                            sort: 2
                        )
                    )
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    vm.toggleFavoriteCategory(spec)
                } label: {
                    Image(systemName: vm.isCategoryFavorited(spec) ? "star.fill" : "star")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(vm.isCategoryFavorited(spec) ? Color(argb: 0xFFF59E0B) : palette.textPrimary)
                }
                .accessibilityLabel(vm.isCategoryFavorited(spec) ? "取消收藏分类" : "收藏分类")

                Menu {
                    Button {
                        vm.openCollection(CollectionRouteSpec(
                            title: "\(spec.title) · 热门排行",
                            subtitle: spec.subtitle,
                            mode: .chart,
                            categoryId: spec.categoryId,
                            subcategory: spec.subcategory,
                            sort: 1
                        ))
                    } label: {
                        Label("查看热门节目排行", systemImage: "chart.line.uptrend.xyaxis")
                    }

                    Button {
                        vm.openCollection(CollectionRouteSpec(
                            title: "\(spec.title) · 精选",
                            subtitle: spec.subtitle,
                            mode: .grid,
                            categoryId: spec.categoryId,
                            subcategory: spec.subcategory,
                            sort: 0,
                            highScoreFirst: true
                        ))
                    } label: {
                        Label("浏览精选节目", systemImage: "sparkles")
                    }

                    Button {
                        vm.openCollection(CollectionRouteSpec(
                            title: "\(spec.title) · 最新上架",
                            subtitle: spec.subtitle,
                            mode: .grid,
                            categoryId: spec.categoryId,
                            subcategory: spec.subcategory,
                            sort: 2
                        ))
                    } label: {
                        Label("浏览最新上架", systemImage: "clock.arrow.circlepath")
                    }

                    Divider()

                    Button {
                        Task { await loader.reload(vm: vm) }
                    } label: {
                        Label("刷新分类内容", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                }
                .accessibilityLabel("更多操作")
            }
        }
        .task {
            await loader.loadIfNeeded(vm: vm)
        }
        .refreshable {
            await loader.reload(vm: vm)
        }
    }

    // MARK: - Full-Bleed Colored Gradient Hero Banner (Exact Apple Podcasts Style)

    private var heroBanner: some View {
        // Content sits cleanly below the native Liquid Glass nav bar (110pt tall),
        // while its bottom-anchored gradient bleeds seamlessly upward behind nav bar, status bar, and pull-to-refresh.
        let contentHeight: CGFloat = 110
        let visibleGradientHeight: CGFloat = 240
        return ZStack(alignment: .bottomLeading) {
            // Decorative dark-tinted editorial SF Symbol watermark right-of-center
            HStack {
                Spacer()
                ZStack {
                    Image(systemName: theme.icon)
                        .font(.system(size: 86, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.22))
                    Image(systemName: theme.icon)
                        .font(.system(size: 86, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.10))
                        .offset(x: -1.5, y: -1.5)
                        .mask(
                            LinearGradient(
                                colors: [.white, .clear],
                                startPoint: .topLeading,
                                endPoint: .center
                            )
                        )
                }
                .padding(.trailing, 74)
                .padding(.bottom, 16)
            }
            .allowsHitTesting(false)

            // Bold white category title bottom-left
            Text(spec.title)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                .padding(.leading, 20)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: contentHeight, alignment: .bottomLeading)
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                theme.primary
                    .frame(height: 520)
                LinearGradient(
                    colors: [theme.primary, theme.secondary],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: visibleGradientHeight)
            }
        }
    }

    // MARK: - Section 1: 热门节目排行 › (Horizontal Ranked Carousel)

    private var topShowsCarouselSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            hubSectionHeader(title: "热门节目排行") {
                vm.openCollection(CollectionRouteSpec(
                    title: "\(spec.title) · 热门排行",
                    subtitle: spec.subtitle,
                    mode: .chart,
                    categoryId: spec.categoryId,
                    subcategory: spec.subcategory,
                    sort: 1
                ))
            }

            if loader.loading && loader.rankingAlbums.isEmpty {
                horizontalArtworkSkeleton(showRank: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(loader.rankingAlbums.enumerated()), id: \.element.id) { idx, album in
                            rankedCarouselTile(album: album, rank: idx + 1)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .compatScrollClipDisabled()
            }
        }
    }

    private func rankedCarouselTile(album: Album, rank: Int) -> some View {
        let st = loader.stats[album.id]
        let meta: String = {
            if !album.artist.isEmpty { return album.artist }
            if let c = st?.playCount, c > 0 { return Formatters.playCount(c) }
            return album.total > 0 ? "共 \(album.total) 集" : "热门节目"
        }()

        return Button {
            vm.openAlbum(albumId: album.id, seed: album)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                CoverImage(urlString: album.coverUrl, size: 170, cornerRadius: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.08), radius: 7, y: 3)

                Text("\(rank)")
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                    .foregroundStyle(palette.textPrimary)
                    .padding(.top, 4)

                Text(album.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(meta)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 170, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    // MARK: - Section 2: 更多<分类名>内容 (Horizontal Broadcast-Arc Subcategory Cards)

    private var moreSubcategoriesSection: some View {
        let cardTextColor: Color = theme.useDarkCardInk ? Color.black.opacity(0.72) : .white
        let cardArcColor: Color = theme.useDarkCardInk ? Color.black.opacity(0.28) : Color.white.opacity(0.38)

        return VStack(alignment: .leading, spacing: 14) {
            Text("更多\(spec.title)内容")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(subcards) { card in
                        Button {
                            vm.openCollection(CollectionRouteSpec(
                                title: card.title,
                                subtitle: "\(spec.title) · \(card.title)",
                                mode: .grid,
                                categoryId: card.categoryId,
                                subcategory: card.subcategory,
                                sort: card.sort
                            ))
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: theme.useDarkCardInk
                                                ? [theme.cardFill, theme.cardFill.opacity(0.94)]
                                                : [theme.cardFill, theme.secondary],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )

                                HStack(spacing: 10) {
                                    BroadcastArcsGlyph(side: .leading, color: cardArcColor)
                                    Text(card.title)
                                        .font(.system(size: 21, weight: .semibold))
                                        .foregroundStyle(cardTextColor)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    BroadcastArcsGlyph(side: .trailing, color: cardArcColor)
                                }
                                .padding(.horizontal, 14)
                            }
                            .frame(width: 244, height: 108)
                            .shadow(color: theme.secondary.opacity(palette.isDark ? 0.25 : 0.16), radius: 8, y: 4)
                        }
                        .buttonStyle(PressableButtonStyle(scale: 0.96))
                        .accessibilityLabel(card.title)
                    }
                }
                .padding(.horizontal, 16)
            }
            .compatScrollClipDisabled()
        }
    }

    // MARK: - Sections 3 & 4: 精选 › / 最新上架 › Horizontal Large Artwork Carousels

    private func curatedCarouselSection(
        title: String,
        albums: [Album],
        destinationSpec: CollectionRouteSpec
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            hubSectionHeader(title: title) {
                vm.openCollection(destinationSpec)
            }

            if loader.loading && albums.isEmpty {
                horizontalArtworkSkeleton(showRank: false)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(albums) { album in
                            curatedCarouselTile(album: album)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .compatScrollClipDisabled()
            }
        }
    }

    private func curatedCarouselTile(album: Album) -> some View {
        let st = loader.stats[album.id]
        let meta: String = {
            if !album.artist.isEmpty { return album.artist }
            if st?.finished == true { return "已完结" }
            if let c = st?.playCount, c > 0 { return Formatters.playCount(c) }
            return album.total > 0 ? "共 \(album.total) 集" : "精选节目"
        }()

        return Button {
            vm.openAlbum(albumId: album.id, seed: album)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                CoverImage(urlString: album.coverUrl, size: 170, cornerRadius: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.08), radius: 7, y: 3)

                Text(album.title)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .padding(.top, 2)

                Text(meta)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 170, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    private func hubSectionHeader(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.textSecondary.opacity(0.65))
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func horizontalArtworkSkeleton(showRank: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        SkeletonBox(cornerRadius: 12).frame(width: 170, height: 170)
                        if showRank {
                            SkeletonBox(cornerRadius: 4).frame(width: 22, height: 14)
                        }
                        SkeletonBox(cornerRadius: 4).frame(width: 132, height: 14)
                        SkeletonBox(cornerRadius: 4).frame(width: 88, height: 12)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Isolated Per-Page 2-Column Collection / Chart Loader

@MainActor
private final class CollectionBrowseLoader: ObservableObject {
    @Published var albums: [Album] = []
    @Published var stats: [String: HomeAlbumStats] = [:]
    @Published var loading: Bool = false
    @Published var loadingMore: Bool = false
    @Published var hasMore: Bool = false
    @Published var error: String?

    @Published var activeCategoryId: Int
    @Published var activeSubcategory: String?
    @Published var activeSort: Int
    @Published var activeCategoryLabel: String
    @Published var highScoreFirst: Bool

    private let spec: CollectionRouteSpec
    private var page: Int = 1
    private var loadSeq: Int = 0
    private var hasLoadedOnce: Bool = false

    init(spec: CollectionRouteSpec) {
        self.spec = spec
        self.activeCategoryId = spec.categoryId
        self.activeSubcategory = spec.subcategory
        self.activeSort = spec.sort
        self.highScoreFirst = spec.highScoreFirst
        if let matched = BoundCategoryOption.allOptions.first(where: {
            $0.categoryId == spec.categoryId && $0.subcategory == spec.subcategory
        }) {
            self.activeCategoryLabel = matched.label
        } else if let sub = spec.subcategory, !sub.isEmpty {
            self.activeCategoryLabel = sub
        } else {
            self.activeCategoryLabel = "所有类别"
        }
    }

    var sortDisplayLabel: String {
        if highScoreFirst { return "高分口碑" }
        switch activeSort {
        case 2: return "最新上架"
        case 0: return "综合推荐"
        default: return "热门播放"
        }
    }

    func loadIfNeeded(vm: MainViewModel) async {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await reload(vm: vm)
    }

    func selectCategoryOption(_ option: BoundCategoryOption, vm: MainViewModel) {
        activeCategoryId = option.categoryId
        activeSubcategory = option.subcategory
        activeCategoryLabel = option.label
        Task { await reload(vm: vm) }
    }

    func selectSubcategory(_ sub: String?, label: String, vm: MainViewModel) {
        activeSubcategory = sub
        activeCategoryLabel = label
        Task { await reload(vm: vm) }
    }

    func selectSort(_ sort: Int, highScore: Bool = false, vm: MainViewModel) {
        activeSort = sort
        highScoreFirst = highScore
        Task { await reload(vm: vm) }
    }

    func reload(vm: MainViewModel) async {
        loadSeq += 1
        let seq = loadSeq
        loading = true
        error = nil
        page = 1

        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let exp = XmlyExperience(client: client)
            let res = try await exp.categoryAlbums(
                categoryId: activeCategoryId,
                subcategory: activeSubcategory,
                sort: activeSort,
                page: 1,
                pageSize: 20
            )
            guard seq == loadSeq else { return }

            var mergedAlbums: [Album] = []
            var seenIds: Set<String> = []
            var mergedStats = res.stats

            // 热播总榜在默认全类目最热态下，置顶喜马拉雅实时首页热播榜并无缝衔接分页列表
            let shouldPrependRanking = spec.includeHomeRanking
                && activeCategoryId == 3
                && activeSubcategory == nil
                && activeSort == 1
                && !highScoreFirst

            if shouldPrependRanking, let rankSec = vm.sections.first(where: { $0.isRanking }) {
                for a in rankSec.albums where seenIds.insert(a.id).inserted {
                    mergedAlbums.append(a)
                }
                for (k, v) in rankSec.stats {
                    mergedStats[k] = v
                }
            }

            var pageAlbums = res.albums
            if highScoreFirst {
                pageAlbums.sort { a, b in
                    let sa = mergedStats[a.id]?.score ?? 0
                    let sb = mergedStats[b.id]?.score ?? 0
                    if abs(sa - sb) > 0.01 { return sa > sb }
                    return (mergedStats[a.id]?.playCount ?? 0) > (mergedStats[b.id]?.playCount ?? 0)
                }
            }

            for a in pageAlbums where seenIds.insert(a.id).inserted {
                mergedAlbums.append(a)
            }

            albums = mergedAlbums
            stats = mergedStats
            hasMore = res.hasMore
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

    func loadMore(vm: MainViewModel) async {
        guard !loading, !loadingMore, hasMore else { return }
        let seq = loadSeq
        let nextPage = page + 1
        loadingMore = true
        defer { if seq == loadSeq { loadingMore = false } }

        do {
            let client = try vm.container.client(vm.container.activeAccount)
            let exp = XmlyExperience(client: client)
            let res = try await exp.categoryAlbums(
                categoryId: activeCategoryId,
                subcategory: activeSubcategory,
                sort: activeSort,
                page: nextPage,
                pageSize: 20
            )
            guard seq == loadSeq else { return }
            let existing = Set(albums.map { $0.id })
            let fresh = res.albums.filter { !existing.contains($0.id) }
            albums.append(contentsOf: fresh)
            for (k, v) in res.stats { stats[k] = v }
            page = nextPage
            hasMore = res.hasMore && !fresh.isEmpty
        } catch {
            // Silent pagination failure; user can tap retry button below
        }
    }
}

// MARK: - Apple Podcasts Native 2-Column Ranked Chart (.chart) & Editorial Grid (.grid) View

private struct CollectionGridBrowseView: View {
    @ObservedObject var vm: MainViewModel
    let spec: CollectionRouteSpec

    @StateObject private var loader: CollectionBrowseLoader
    @Environment(\.palette) private var palette

    private let twoColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    init(vm: MainViewModel, spec: CollectionRouteSpec) {
        self.vm = vm
        self.spec = spec
        self._loader = StateObject(wrappedValue: CollectionBrowseLoader(spec: spec))
    }

    private var currentSubcategories: [HomeSubcategory] {
        guard let cat = vm.allCategories.flatMap({ $0.categories }).first(where: { $0.id == loader.activeCategoryId }) else {
            return []
        }
        if loader.activeCategoryId == 3 {
            let verified = ["幻想", "武侠", "悬疑", "都市", "言情", "历史", "文学", "生活", "经典", "成长", "商业"]
            return verified.compactMap { name in
                cat.subcategories.first(where: { $0.name == name })
            }
        }
        return Array(cat.subcategories.prefix(12))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let err = loader.error {
                    HStack {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Spacer()
                        Button("重试") {
                            Task { await loader.reload(vm: vm) }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.primary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.red.opacity(0.08)))
                }

                chartSortStrip

                if loader.loading && loader.albums.isEmpty {
                    skeletonGrid
                } else if loader.albums.isEmpty && loader.error == nil {
                    VStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up.slash")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(palette.textSecondary)
                        Text("当前分类暂无节目")
                            .font(.subheadline)
                            .foregroundStyle(palette.textSecondary)
                        Button("切换到全部有声书") {
                            loader.selectCategoryOption(BoundCategoryOption.allOptions[0], vm: vm)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 64)
                } else {
                    LazyVGrid(columns: twoColumns, spacing: 22) {
                        ForEach(Array(loader.albums.enumerated()), id: \.element.id) { idx, album in
                            collectionGridTile(album: album, rank: idx + 1)
                                .onAppear {
                                    if idx >= loader.albums.count - 4 && loader.hasMore && !loader.loadingMore {
                                        Task { await loader.loadMore(vm: vm) }
                                    }
                                }
                        }
                    }

                    if loader.loadingMore {
                        HStack(spacing: 8) {
                            Spacer()
                            ProgressView()
                            Text("正在加载更多节目…")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                        }
                        .padding(.vertical, 14)
                    } else if loader.hasMore {
                        Button("加载更多") {
                            Task { await loader.loadMore(vm: vm) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(palette.primaryContainer))
                        .buttonStyle(.plain)
                    }
                }

                PlayerClearanceSpacer(hasMiniPlayer: vm.playingTitle != nil)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(spec.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                trailingFilterMenu
            }
        }
        .task {
            await loader.loadIfNeeded(vm: vm)
        }
        .refreshable {
            await loader.reload(vm: vm)
        }
    }

    // MARK: - Apple Podcasts Top-Right "所有类别 ⌄" Glass Pill Menu (Unified for Charts & Explore Grids)

    @ViewBuilder
    private var trailingFilterMenu: some View {
        Menu {
            Section("切换分类") {
                ForEach(BoundCategoryOption.allOptions) { opt in
                    Button {
                        loader.selectCategoryOption(opt, vm: vm)
                    } label: {
                        if loader.activeCategoryId == opt.categoryId && loader.activeSubcategory == opt.subcategory {
                            Label(opt.label, systemImage: "checkmark")
                        } else {
                            Text(opt.label)
                        }
                    }
                }
            }

            if !currentSubcategories.isEmpty {
                Section("当前细分题材") {
                    ForEach(currentSubcategories) { sub in
                        Button {
                            loader.selectSubcategory(sub.name, label: sub.name, vm: vm)
                        } label: {
                            if loader.activeSubcategory == sub.name {
                                Label(sub.name, systemImage: "checkmark")
                            } else {
                                Text(sub.name)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(loader.activeCategoryLabel)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(palette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .accessibilityLabel("切换分类")
    }

    private var chartSortStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                sortPill(title: "热门播放", selected: loader.activeSort == 1 && !loader.highScoreFirst) {
                    loader.selectSort(1, highScore: false, vm: vm)
                }
                sortPill(title: spec.mode == .chart ? "新书飙升" : "最新上架", selected: loader.activeSort == 2 && !loader.highScoreFirst) {
                    loader.selectSort(2, highScore: false, vm: vm)
                }
                if spec.mode == .grid {
                    sortPill(title: "综合推荐", selected: loader.activeSort == 0 && !loader.highScoreFirst) {
                        loader.selectSort(0, highScore: false, vm: vm)
                    }
                }
                sortPill(title: "高分口碑", selected: loader.highScoreFirst) {
                    loader.selectSort(1, highScore: true, vm: vm)
                }
            }
        }
    }

    private func sortPill(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? .white : palette.textPrimary)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(selected ? palette.primary : palette.cardHigh)
                )
        }
        .buttonStyle(PressableButtonStyle(scale: 0.95))
    }

    // MARK: - 2-Column Apple Podcasts Grid Tile (Ranked Chart vs Editorial Grid)

    private func collectionGridTile(album: Album, rank: Int) -> some View {
        let st = loader.stats[album.id]
        return Button {
            vm.openAlbum(albumId: album.id, seed: album)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                SquareCoverImage(urlString: album.coverUrl, maxPixel: 380, cornerRadius: 12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.08), radius: 7, y: 3)

                if spec.mode == .chart {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(rank)")
                            .font(.system(size: 16, weight: .bold).monospacedDigit())
                            .foregroundStyle(rank <= 3 ? palette.primary : palette.textPrimary)
                        Spacer()
                        if let score = st?.score {
                            Text(String(format: "%.1f分", score))
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.primary)
                        }
                    }
                    .padding(.top, 2)

                    Text(album.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    let meta: String = {
                        var parts: [String] = []
                        if !album.artist.isEmpty { parts.append(album.artist) }
                        if let c = st?.playCount, c > 0 { parts.append(Formatters.playCount(c)) }
                        return parts.isEmpty ? (album.total > 0 ? "共 \(album.total) 集" : "热门节目") : parts.joined(separator: " · ")
                    }()
                    Text(meta)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                } else {
                    Text(album.title)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 1)

                    HStack(spacing: 5) {
                        let meta: String = {
                            if st?.finished == true { return "已完结" }
                            if !album.artist.isEmpty { return album.artist }
                            if album.total > 0 { return "共 \(album.total) 集" }
                            return "精选节目"
                        }()
                        Text(meta)
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        if let score = st?.score {
                            Text(String(format: "%.1f分", score))
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(palette.primary)
                        } else if let c = st?.playCount, c > 0 {
                            Text(Formatters.playCount(c))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.97))
    }

    private var skeletonGrid: some View {
        LazyVGrid(columns: twoColumns, spacing: 20) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBox(cornerRadius: 12).aspectRatio(1, contentMode: .fit)
                    SkeletonBox(cornerRadius: 4).frame(height: 15)
                    SkeletonBox(cornerRadius: 4).frame(width: 96, height: 12)
                }
            }
        }
    }
}
