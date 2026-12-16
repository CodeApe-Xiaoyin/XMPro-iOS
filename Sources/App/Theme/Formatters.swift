import Foundation

public enum Formatters {
    public static func listeningTime(_ seconds: Int) -> String {
        let capped = min(max(0, seconds), XmlyIdentifiers.maxUsageSeconds)
        let mins = capped / 60
        let hours = mins / 60
        let rem = mins % 60
        if hours == 0 { return "\(rem) 分" }
        if rem == 0 { return "\(hours) 小时" }
        return "\(hours) 小时 \(rem) 分"
    }

    public static func quality(_ type: String) -> String {
        switch type.lowercased() {
        case "auto": return "自动"
        case "m4a_128": return "AAC 128k"
        case "m4a_64": return "AAC 64k"
        case "m4a_24": return "AAC 24k"
        case "mp3_64": return "MP3 64k"
        case "mp3_32": return "MP3 32k"
        case "tingyou_aac": return "听友源 · AAC"
        case "rss_audio": return "RSS · 直链"
        default: return type.isEmpty ? "自动" : type
        }
    }

    public static func durationMs(_ ms: Int64) -> String {
        durationSeconds(Double(max(0, ms)) / 1000.0)
    }

    public static func durationSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public static func bytes(_ count: Int64) -> String {
        let kb = 1024.0
        let mb = kb * 1024.0
        let gb = mb * 1024.0
        let val = Double(max(0, count))
        if val >= gb { return String(format: "%.2f GB", val / gb) }
        if val >= mb { return String(format: "%.1f MB", val / mb) }
        if val >= kb { return String(format: "%.0f KB", val / kb) }
        return "\(max(0, count)) B"
    }

    public static func playCount(_ count: Int64) -> String {
        if count >= 100_000_000 {
            return String(format: "%.1f亿", Double(count) / 100_000_000.0)
        }
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000.0)
        }
        return "\(count)"
    }

    private static let formatterLock = NSLock()
    private static let checkedTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M-d HH:mm"
        return f
    }()
    private static let dayHeaderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月d日"
        return f
    }()

    public static func checkedTime(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return checkedTimeFormatter.string(from: date)
    }

    public static func dayHeader(_ ms: Int64) -> String {
        guard ms > 0 else { return "更早" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        formatterLock.lock()
        defer { formatterLock.unlock() }
        return dayHeaderFormatter.string(from: date)
    }

    public static func shortDate(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天" }
        if cal.isDateInYesterday(date) { return "昨天" }
        let comps = cal.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1)月\(comps.day ?? 1)日"
    }

    public static func remainingMinutesLabel(positionMs: Int64, durationMs: Int64) -> String {
        let remSec = max(0, Int((max(0, durationMs - positionMs)) / 1000))
        if remSec < 60 {
            return remSec > 0 ? "剩 \(remSec) 秒" : "继续播放"
        }
        let mins = max(1, (remSec + 30) / 60)
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m > 0 ? "\(h)小时\(m)分" : "\(h)小时"
        }
        return "\(mins)分钟"
    }

    public static func tiers(total: Int, step: Int = 100) -> [(start: Int, end: Int)] {
        guard total > 0 else { return [] }
        var result: [(Int, Int)] = []
        var cur = 1
        while cur <= total {
            let end = min(total, cur + step - 1)
            result.append((cur, end))
            cur = end + 1
        }
        return result
    }
}
