import CoreGraphics
import SwiftUI
import UIKit

public struct ArtworkColors: Equatable {
    public let primary: Color
    public let secondary: Color

    public static let fallback = ArtworkColors(
        primary: Color(hue: 0.62, saturation: 0.30, brightness: 0.34),
        secondary: Color(hue: 0.68, saturation: 0.36, brightness: 0.14)
    )
}

/// Zero-dependency dominant artwork color extractor modeled after Kumone's ArtworkPalette.
///
/// Renders any cover image into a tiny 10×10 RGBA buffer, computes a weighted
/// circular hue mean favoring saturated mid-tone pixels, and returns a readable
/// dark-stage primary/secondary gradient pair.
public enum ArtworkPalette {
    private static let lock = NSLock()
    private static var cache: [String: ArtworkColors] = [:]
    private static var cacheOrder: [String] = []
    private static let maxEntries = 120

    public static func cached(for urlString: String) -> ArtworkColors? {
        lock.lock()
        defer { lock.unlock() }
        return cache[urlString]
    }

    public static func extract(from image: UIImage, cacheKey: String) -> ArtworkColors {
        if let hit = cached(for: cacheKey) { return hit }
        guard let cgImage = image.cgImage else { return .fallback }
        let colors = compute(from: cgImage)
        lock.lock()
        if cache[cacheKey] == nil {
            cacheOrder.append(cacheKey)
            if cacheOrder.count > maxEntries {
                let oldest = cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        cache[cacheKey] = colors
        lock.unlock()
        return colors
    }

    private static func compute(from cgImage: CGImage) -> ArtworkColors {
        let size = 10
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var sinSum: Double = 0
        var cosSum: Double = 0
        var satSum: Double = 0
        var briSum: Double = 0
        var totalWeight: Double = 0

        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0
            let a = Double(pixels[idx + 3]) / 255.0
            if a < 0.2 { continue }

            let maxV = max(r, g, b)
            let minV = min(r, g, b)
            let delta = maxV - minV
            let brightness = maxV
            let saturation = maxV > 0 ? (delta / maxV) : 0
            var hue: Double = 0
            if delta > 0.0001 {
                if maxV == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                } else if maxV == g {
                    hue = (b - r) / delta + 2.0
                } else {
                    hue = (r - g) / delta + 4.0
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }

            let weight = (0.12 + saturation) * (1.0 - abs(brightness - 0.55) * 0.85)
            let angle = hue * 2.0 * .pi
            sinSum += sin(angle) * weight
            cosSum += cos(angle) * weight
            satSum += saturation * weight
            briSum += brightness * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else { return .fallback }
        var avgHue = atan2(sinSum, cosSum) / (2.0 * .pi)
        if avgHue < 0 { avgHue += 1.0 }
        let avgSat = min(0.72, max(0.18, satSum / totalWeight))
        let avgBri = min(0.46, max(0.28, (briSum / totalWeight) * 0.72))

        let secondaryHue = (avgHue + 0.06).truncatingRemainder(dividingBy: 1.0)
        let secondarySat = min(0.78, avgSat * 1.1)
        let secondaryBri = min(0.22, max(0.11, avgBri * 0.48))

        return ArtworkColors(
            primary: Color(hue: avgHue, saturation: avgSat, brightness: avgBri),
            secondary: Color(hue: secondaryHue, saturation: secondarySat, brightness: secondaryBri)
        )
    }
}
