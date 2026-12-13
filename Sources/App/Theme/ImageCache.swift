import Foundation
import ImageIO
import SwiftUI
import UIKit

public extension Notification.Name {
    static let xmproPurgeCoverBitmaps = Notification.Name("com.teikengstudio.xmpro.purgeCoverBitmaps")
    static let xmproRestoreCoverBitmaps = Notification.Name("com.teikengstudio.xmpro.restoreCoverBitmaps")
}

/// Memory-bounded, hardware-downsampling image cache with in-flight request
/// deduplication and synchronous memory-hit fast path (Kumone-inspired).
public final class ImageCache {
    public static let shared = ImageCache()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCache: URLCache
    private let session: URLSession
    private let decodeQueue = DispatchQueue(
        label: "com.teikengstudio.xmpro.image.decode",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let inflightLock = NSLock()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    private init() {
        memoryCache.countLimit = 48
        memoryCache.totalCostLimit = 8 * 1024 * 1024 // Hard 8 MB bitmap cap

        let cache = URLCache(
            memoryCapacity: 512 * 1024,
            diskCapacity: 40 * 1024 * 1024,
            diskPath: "xmpro_cover_cache"
        )
        self.diskCache = cache

        let config = URLSessionConfiguration.default
        config.urlCache = cache
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = ["User-Agent": XmlyUserAgent.mediaStream]
        self.session = URLSession(configuration: config)

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.purgeDecodedBitmapsOnly()
        }
    }

    public func purgeDecodedBitmapsOnly() {
        memoryCache.removeAllObjects()
        URLCache.shared.memoryCapacity = 512 * 1024
        URLCache.shared.removeAllCachedResponses()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .xmproPurgeCoverBitmaps, object: nil)
        }
    }

    public func notifyForegroundRestore() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .xmproRestoreCoverBitmaps, object: nil)
        }
    }

    public func cachedImage(for urlString: String, maxPixel: Int) -> UIImage? {
        let key = cacheKey(urlString: urlString, maxPixel: maxPixel)
        return memoryCache.object(forKey: key)
    }

    public func loadImage(urlString: String, maxPixel: Int) async -> UIImage? {
        let keyStr = cacheKeyString(urlString: urlString, maxPixel: maxPixel)
        if let hit = memoryCache.object(forKey: keyStr as NSString) {
            return hit
        }

        let task: Task<UIImage?, Never> = inflightLock.withLock {
            if let existing = inflight[keyStr] {
                return existing
            }
            let created = Task.detached(priority: .userInitiated) { [weak self] () -> UIImage? in
                guard let self else { return nil }
                defer {
                    _ = self.inflightLock.withLock {
                        self.inflight.removeValue(forKey: keyStr)
                    }
                }
                guard let url = URL(string: urlString) else { return nil }
                do {
                    let (data, response) = try await self.session.data(from: url)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        return nil
                    }
                    guard !data.isEmpty, data.count <= 10 * 1024 * 1024 else { return nil }
                    guard let decoded = await self.downsample(data: data, maxPixel: maxPixel) else { return nil }
                    let cost = Int(decoded.size.width * decoded.scale * decoded.size.height * decoded.scale * 4)
                    self.memoryCache.setObject(decoded, forKey: keyStr as NSString, cost: cost)
                    return decoded
                } catch {
                    return nil
                }
            }
            inflight[keyStr] = created
            return created
        }

        return await task.value
    }

    private func cacheKeyString(urlString: String, maxPixel: Int) -> String {
        let bucket = ((maxPixel + 63) / 64) * 64
        return "\(urlString)#\(bucket)"
    }

    private func cacheKey(urlString: String, maxPixel: Int) -> NSString {
        cacheKeyString(urlString: urlString, maxPixel: maxPixel) as NSString
    }

    private func downsample(data: Data, maxPixel: Int) async -> UIImage? {
        await withCheckedContinuation { continuation in
            decodeQueue.async {
                let sourceOpts: [CFString: Any] = [
                    kCGImageSourceShouldCache: false,
                ]
                guard let source = CGImageSourceCreateWithData(data as CFData, sourceOpts as CFDictionary) else {
                    continuation.resume(returning: nil)
                    return
                }
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixel),
                ]
                guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: UIImage(cgImage: cgImage))
            }
        }
    }
}
