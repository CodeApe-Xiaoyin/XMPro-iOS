import Foundation

/// 统一生成与当前真实 iOS 设备硬件、系统版本和系统网络栈一致的喜马拉雅 iOS User-Agent。
public enum XmlyUserAgent {
    public static let appVersion = "9.4.32"

    /// 当前设备真实硬件标识符（真机如 `iPhone16,2` / `iPhone17,1`；模拟器或 macOS 单测回退为 `iPhone16,2`）。
    public static let hardwareModel: String = {
        var sysinfo = utsname()
        uname(&sysinfo)
        let raw = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
        if raw.hasPrefix("iPhone") || raw.hasPrefix("iPad") {
            return raw
        }
        return "iPhone16,2"
    }()

    /// 当前设备真实 iOS 系统版本号（真机如 `18.2` / `18.3.1`；macOS 单测回退为 `18.2`）。
    public static let osVersion: String = {
        #if os(iOS)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.patchVersion > 0 {
            return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }
        return "\(v.majorVersion).\(v.minorVersion)"
        #else
        return "18.2"
        #endif
    }()

    /// 当前运行环境的真实 Darwin 内核版本号（例如 `24.2.0`）。
    public static let darwinVersion: String = {
        var sysinfo = utsname()
        uname(&sysinfo)
        let raw = withUnsafePointer(to: &sysinfo.release) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) {
                String(cString: $0)
            }
        }
        return raw.isEmpty ? "24.2.0" : raw
    }()

    /// 当前运行环境的真实系统 CFNetwork 框架版本号。
    public static let cfNetworkVersion: String = {
        if let bundle = Bundle(identifier: "com.apple.CFNetwork"),
           let ver = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           !ver.isEmpty {
            return ver
        }
        return "1568.200.51"
    }()

    /// 喜马拉雅 iOS 原生接口 User-Agent（如 `ting_v9.4.32_c5(CFNetwork, iOS 18.2, iPhone16,2)`）。
    public static let nativeAPI: String =
        "ting_v\(appVersion)_c5(CFNetwork, iOS \(osVersion), \(hardwareModel))"

    /// 喜马拉雅 iOS 音频流、重定向、下载与封面资源 User-Agent（如 `ting/9.4.32 CFNetwork/1568.200.51 Darwin/24.2.0`）。
    public static let mediaStream: String =
        "ting/\(appVersion) CFNetwork/\(cfNetworkVersion) Darwin/\(darwinVersion)"

    /// 喜马拉雅 iOS 网页端（`www.ximalaya.com`）真实 Safari / Mobile WebKit User-Agent。
    public static let mobileWeb: String = {
        let underscored = osVersion.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(underscored) like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(osVersion) Mobile/15E148 Safari/604.1"
    }()

    /// 公开读接口（评论、跳过头尾）专用的匿名 iOS 设备 Cookie（不携带真实登录态）。
    public static let anonymousIOSCookie: String =
        "1&_device=iPhone&a1b2c3d4-e5f6-4789-abcd-ef0123456789&\(appVersion); " +
        "channel=ios-b1; impl=com.gemd.iting; appid=1463"

    /// 短信登录（passport）使用的真实 iOS 设备 Cookie。
    public static func passportIOSCookie(deviceId: String) -> String {
        "1&_device=iPhone&\(deviceId)&\(appVersion);channel=ios-b1;" +
            "impl=com.gemd.iting;osversion=\(osVersion);" +
            "device_model=\(hardwareModel);XIM=;net-mode=WIFI;manufacturer=Apple;"
    }
}
