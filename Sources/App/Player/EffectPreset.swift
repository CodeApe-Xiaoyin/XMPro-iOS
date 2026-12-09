import Foundation

public enum EffectPreset: String, CaseIterable, Identifiable {
    case off = "off"
    case sleep = "sleep"
    case cinema = "cinema"
    case denoise = "denoise"
    case valley = "valley"
    case surround = "surround"
    case vocal = "vocal"
    case fastPace = "fast_pace"
    case restore = "restore"
    case live = "live"
    case loudness = "loudness"
    case pureVocal = "pure_vocal"
    case bass = "bass"
    case suspense = "suspense"
    case lyrical = "lyrical"
    case alphaWave = "alpha_wave"
    case gallery = "gallery"
    case cafe = "cafe"
    case library = "library"
    case vinyl = "vinyl"
    case tape = "tape"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .off: return "关闭"
        case .sleep: return "助眠音效"
        case .cinema: return "剧院混响"
        case .denoise: return "智能降噪"
        case .valley: return "山谷混响"
        case .surround: return "环绕立体声"
        case .vocal: return "清澈人声"
        case .fastPace: return "快节奏"
        case .restore: return "智能修复"
        case .live: return "现场环绕"
        case .loudness: return "音量均衡"
        case .pureVocal: return "人声独享"
        case .bass: return "超重低音"
        case .suspense: return "恐怖悬疑"
        case .lyrical: return "深沉抒情"
        case .alphaWave: return "α脑波"
        case .gallery: return "艺术馆"
        case .cafe: return "咖啡馆"
        case .library: return "图书馆"
        case .vinyl: return "黑胶"
        case .tape: return "磁带"
        }
    }

    public var subtitle: String {
        switch self {
        case .off: return "原声直出，不做额外音效处理"
        case .sleep: return "柔和低频与暖色滤波，睡前听书更放松"
        case .cinema: return "提升空间感，让声音更空灵、立体"
        case .denoise: return "在保护人声前提下，压低底噪与嘶声"
        case .valley: return "空旷开阔、深远悠长的山谷回响"
        case .surround: return "拓宽立体声宽度与纵深，享受沉浸感"
        case .vocal: return "人声更突出明亮，感染力十足"
        case .fastPace: return "智能收紧音频停顿，节奏更紧凑"
        case .restore: return "增强声音通透度与清晰层次"
        case .live: return "基于空间环境模拟，体验临场音效"
        case .loudness: return "平衡声音动态，听感更稳定"
        case .pureVocal: return "突出主体人声，减少背景干扰"
        case .bass: return "更浑厚深沉、富有弹性的低音下潜"
        case .suspense: return "深沉低频与冷峻氛围，适合悬疑有声剧"
        case .lyrical: return "模拟安静空间，感受克制温暖的人文倾诉"
        case .alphaWave: return "轻柔助眠声场，建议佩戴耳机使用"
        case .gallery: return "清亮开阔的展厅声场，层次分明"
        case .cafe: return "置身慵懒温暖的咖啡馆，放松听故事"
        case .library: return "安静克制的近耳人声，让听书更专注"
        case .vinyl: return "模拟复古黑胶播放，暖声与细微质感"
        case .tape: return "经典磁带中频染色与轻柔磁头气息"
        }
    }

    public static func of(_ id: String?) -> EffectPreset {
        guard let id else { return .off }
        return EffectPreset(rawValue: id) ?? .off
    }
}
