import SwiftUI

public struct ThemePreset: Identifiable, Equatable {
    public var id: UInt32 { argb }
    public let name: String
    public let argb: UInt32

    public var color: Color { Color(argb: argb) }

    public static let defaultArgb: UInt32 = 0xFFE57373
    public static let presets: [ThemePreset] = [
        ThemePreset(name: "珊瑚", argb: 0xFFE57373),
        ThemePreset(name: "樱粉", argb: 0xFFF06292),
        ThemePreset(name: "琥珀", argb: 0xFFFB8C00),
        ThemePreset(name: "森绿", argb: 0xFF43A047),
        ThemePreset(name: "青瓷", argb: 0xFF26A69A),
        ThemePreset(name: "静谧蓝", argb: 0xFF42A5F5),
        ThemePreset(name: "紫罗兰", argb: 0xFF9575CD),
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
        let (h, rawS, _) = Self.rgbToHsl(argb: seedArgb)
        let s = max(0.28, min(0.92, rawS))
        func tone(_ l: Double, _ chroma: Double? = nil) -> Color {
            Self.hsl(h: h, s: chroma ?? s, l: l)
        }
        if dark {
            let primary = tone(0.66, max(0.45, min(0.82, s * 0.92)))
            let primaryDeep = tone(0.50, max(0.48, min(0.86, s * 0.96)))
            let onPrimary = Color.white
            let primaryContainer = tone(0.28, max(0.22, min(0.52, s * 0.60)))
            let onPrimaryContainer = tone(0.92, 0.30)
            if oled {
                return AppPalette(
                    seedArgb: seedArgb,
                    isDark: true,
                    isOled: true,
                    primary: primary,
                    primaryDeep: primaryDeep,
                    onPrimary: onPrimary,
                    primaryContainer: primaryContainer,
                    onPrimaryContainer: onPrimaryContainer,
                    background: .black,
                    surface: .black,
                    card: Color(argb: 0xFF111112),
                    cardHigh: Color(argb: 0xFF1C1C1E),
                    textPrimary: Color(argb: 0xFFF5F5F7),
                    textSecondary: Color(argb: 0xFF98989F),
                    outline: Color(argb: 0xFF2C2C2E)
                )
            }
            return AppPalette(
                seedArgb: seedArgb,
                isDark: true,
                isOled: false,
                primary: primary,
                primaryDeep: primaryDeep,
                onPrimary: onPrimary,
                primaryContainer: primaryContainer,
                onPrimaryContainer: onPrimaryContainer,
                background: Color(argb: 0xFF0C0C0E),
                surface: Color(argb: 0xFF0C0C0E),
                card: Color(argb: 0xFF17171A),
                cardHigh: Color(argb: 0xFF222226),
                textPrimary: Color(argb: 0xFFF5F5F7),
                textSecondary: Color(argb: 0xFF9A9AA2),
                outline: Color(argb: 0xFF2E2E34)
            )
        } else {
            let primary = tone(0.54, max(0.48, min(0.84, s * 0.95)))
            let primaryDeep = tone(0.42, max(0.52, min(0.88, s)))
            return AppPalette(
                seedArgb: seedArgb,
                isDark: false,
                isOled: false,
                primary: primary,
                primaryDeep: primaryDeep,
                onPrimary: .white,
                primaryContainer: tone(0.93, max(0.22, min(0.50, s * 0.55))),
                onPrimaryContainer: tone(0.32, 0.55),
                background: Color(argb: 0xFFF7F7F9),
                surface: Color(argb: 0xFFF7F7F9),
                card: .white,
                cardHigh: Color(argb: 0xFFEFEFF3),
                textPrimary: Color(argb: 0xFF16161A),
                textSecondary: Color(argb: 0xFF6E6E78),
                outline: Color(argb: 0xFFE2E2E8)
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

// MARK: - Progressive Glass & Interactive Button Styles (Kumone-inspired)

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
                return hasMiniPlayer ? 24 : 12
            } else {
                return hasMiniPlayer ? 148 : 88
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
