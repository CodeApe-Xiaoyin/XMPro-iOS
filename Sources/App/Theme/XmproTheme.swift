import SwiftUI

public struct ThemePreset: Identifiable, Equatable {
    public var id: UInt32 { argb }
    public let name: String
    public let argb: UInt32

    public var color: Color { Color(argb: argb) }

    /// Apple 播客标志性电光紫 (#8C2CF8)
    public static let defaultArgb: UInt32 = 0xFF8C2CF8
    public static let presets: [ThemePreset] = [
        ThemePreset(name: "播客紫", argb: 0xFF8C2CF8),
        ThemePreset(name: "星云靛", argb: 0xFF5E5CE6),
        ThemePreset(name: "经典蓝", argb: 0xFF0A84FF),
        ThemePreset(name: "翠影绿", argb: 0xFF30B050),
        ThemePreset(name: "绯红粉", argb: 0xFFFF2D55),
        ThemePreset(name: "暖琥珀", argb: 0xFFFF9500),
        ThemePreset(name: "青瓷蓝", argb: 0xFF32ADE6),
    ]
}

public enum AppAnimation {
    public static let quick: Animation = .easeOut(duration: 0.16)
    public static let standard: Animation = .easeInOut(duration: 0.25)
    public static let smooth: Animation = .easeInOut(duration: 0.35)
    public static let spring: Animation = .spring(response: 0.34, dampingFraction: 0.82)
    public static let bouncy: Animation = .spring(response: 0.40, dampingFraction: 0.68)
    public static let snappy: Animation = .spring(response: 0.26, dampingFraction: 0.84)
    public static let nowPlayingCurve: Animation = .timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.42)
}

public struct AppPalette: Equatable {
    public let seedArgb: UInt32
    public let isDark: Bool
    public let isOled: Bool
    public let primary: Color
    public let primaryDeep: Color
    public let onPrimary: Color
    public let primaryContainer: Color
    public let onPrimaryContainer: Color
    public let background: Color
    public let surface: Color
    public let card: Color
    public let cardHigh: Color
    public let textPrimary: Color
    public let textSecondary: Color
    public let outline: Color

    public var accentGradient: LinearGradient {
        LinearGradient(
            colors: [primary, primaryDeep],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static func == (lhs: AppPalette, rhs: AppPalette) -> Bool {
        lhs.seedArgb == rhs.seedArgb && lhs.isDark == rhs.isDark && lhs.isOled == rhs.isOled
    }

    public static func make(seedArgb: UInt32, dark: Bool, oled: Bool) -> AppPalette {
        let isPodcastPurple = (seedArgb == ThemePreset.defaultArgb)
        let (h, rawS, _) = Self.rgbToHsl(argb: seedArgb)
        let s = max(0.38, min(0.95, rawS))
        func tone(_ l: Double, _ chroma: Double? = nil) -> Color {
            Self.hsl(h: h, s: chroma ?? s, l: l)
        }

        if dark {
            let primary = isPodcastPurple ? Color(argb: 0xFFB066FF) : tone(0.66, max(0.50, min(0.88, s * 0.94)))
            let primaryDeep = isPodcastPurple ? Color(argb: 0xFF8C2CF8) : tone(0.50, max(0.52, min(0.92, s)))
            let primaryContainer = isPodcastPurple ? Color(argb: 0xFF2B1B42) : tone(0.24, max(0.26, min(0.55, s * 0.62)))
            let onPrimaryContainer = isPodcastPurple ? Color(argb: 0xFFD9B8FF) : tone(0.90, 0.42)
            return AppPalette(
                seedArgb: seedArgb,
                isDark: true,
                isOled: oled,
                primary: primary,
                primaryDeep: primaryDeep,
                onPrimary: .white,
                primaryContainer: primaryContainer,
                onPrimaryContainer: onPrimaryContainer,
                background: .black,
                surface: .black,
                card: oled ? Color(argb: 0xFF141416) : Color(argb: 0xFF1C1C1E),
                cardHigh: oled ? Color(argb: 0xFF1F1F23) : Color(argb: 0xFF2C2C2E),
                textPrimary: .white,
                textSecondary: Color(argb: 0xFF8E8E93),
                outline: Color(argb: 0xFF38383A)
            )
        } else {
            // Apple 播客浅色模式：纯白画布 + 电光紫点缀 + 极简中性灰控件
            let primary = isPodcastPurple ? Color(argb: 0xFF8C2CF8) : tone(0.52, max(0.54, min(0.92, s)))
            let primaryDeep = isPodcastPurple ? Color(argb: 0xFF7018DB) : tone(0.42, max(0.56, min(0.94, s)))
            let primaryContainer = isPodcastPurple ? Color(argb: 0xFFF2E9FE) : tone(0.94, max(0.26, min(0.56, s * 0.60)))
            let onPrimaryContainer = isPodcastPurple ? Color(argb: 0xFF7018DB) : tone(0.36, 0.65)
            return AppPalette(
                seedArgb: seedArgb,
                isDark: false,
                isOled: false,
                primary: primary,
                primaryDeep: primaryDeep,
                onPrimary: .white,
                primaryContainer: primaryContainer,
                onPrimaryContainer: onPrimaryContainer,
                background: .white,
                surface: .white,
                card: .white,
                cardHigh: Color(argb: 0xFFF2F2F7),
                textPrimary: .black,
                textSecondary: Color(argb: 0xFF8E8E93),
                outline: Color(argb: 0xFFE5E5EA)
            )
        }
    }

    private static func rgbToHsl(argb: UInt32) -> (Double, Double, Double) {
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        let maxV = max(r, g, b)
        let minV = min(r, g, b)
        let l = (maxV + minV) / 2.0
        if maxV == minV { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2.0 - maxV - minV) : d / (maxV + minV)
        var h: Double
        if maxV == r {
            h = (g - b) / d + (g < b ? 6 : 0)
        } else if maxV == g {
            h = (b - r) / d + 2
        } else {
            h = (r - g) / d + 4
        }
        h /= 6.0
        return (h, s, l)
    }

    private static func hsl(h: Double, s: Double, l: Double) -> Color {
        if s <= 0 {
            return Color(red: l, green: l, blue: l)
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func hue2rgb(_ tRaw: Double) -> Double {
            var t = tRaw
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6 }
            return p
        }
        return Color(
            red: max(0, min(1, hue2rgb(h + 1.0 / 3.0))),
            green: max(0, min(1, hue2rgb(h))),
            blue: max(0, min(1, hue2rgb(h - 1.0 / 3.0)))
        )
    }
}

public extension Color {
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Progressive Liquid Glass & Shared Apple Podcasts Controls

public extension View {
    /// Progressive Liquid Glass on iOS 26+, falling back to system material on iOS 16–25.
    @ViewBuilder
    func compatGlass<S: Shape>(interactive: Bool = false, in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self
                .background(.regularMaterial, in: shape)
                .overlay(
                    shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
        }
        #else
        self
            .background(.regularMaterial, in: shape)
            .overlay(
                shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        #endif
    }

    @ViewBuilder
    func compatScrollClipDisabled() -> some View {
        if #available(iOS 17.0, *) {
            self.scrollClipDisabled()
        } else {
            self
        }
    }
}

/// Apple 播客风格右上角圆形账户头像按钮（点击打开「我的」账户与设置页）。
public struct PodcastsAccountAvatarButton: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.palette) private var palette

    public init(vm: MainViewModel) {
        self.vm = vm
    }

    public var body: some View {
        Button {
            vm.accountSheetOpen = true
        } label: {
            Group {
                if let avatar = vm.currentAccount?.avatarUrl, !avatar.isEmpty {
                    CoverImage(urlString: avatar, size: 38, cornerRadius: 19)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 38, height: 38)
                        .compatGlass(interactive: true, in: Circle())
                }
            }
            .shadow(color: .black.opacity(palette.isDark ? 0.28 : 0.06), radius: 6, y: 2)
        }
        .buttonStyle(PressableButtonStyle(scale: 0.92))
        .accessibilityLabel("我的")
    }
}

public struct PressableButtonStyle: ButtonStyle {
    public var scale: CGFloat
    public init(scale: CGFloat = 0.96) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.90 : 1.0)
            .animation(AppAnimation.quick, value: configuration.isPressed)
    }
}

public struct PlayerClearanceSpacer: View {
    let hasMiniPlayer: Bool

    public init(hasMiniPlayer: Bool) {
        self.hasMiniPlayer = hasMiniPlayer
    }

    public var body: some View {
        let height: CGFloat = {
            if #available(iOS 26.0, *) {
                return hasMiniPlayer ? 88 : 32
            } else {
                return hasMiniPlayer ? 152 : 92
            }
        }()
        Color.clear.frame(height: height)
    }
}

private struct AppPaletteKey: EnvironmentKey {
    static let defaultValue = AppPalette.make(seedArgb: ThemePreset.defaultArgb, dark: false, oled: false)
}

public extension EnvironmentValues {
    var palette: AppPalette {
        get { self[AppPaletteKey.self] }
        set { self[AppPaletteKey.self] = newValue }
    }
}
