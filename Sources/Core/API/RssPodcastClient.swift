import CryptoKit
import Foundation

/// 播客 RSS / Atom 订阅源、网页 RSS 自动嗅探、音频直链与喜马拉雅专辑链接导入客户端。
public final class RssPodcastClient {
    private static let maxFeedBytes = 10 * 1024 * 1024
    private static let directAudioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "flac", "ogg", "opus", "m3u8", "mp4",
    ]
    private static let ximalayaAlbumRegex = try! NSRegularExpression(
        pattern: #"(?:ximalaya\.com/(?:album|sound|[^/]+)|albumId=)/?(\d{5,18})"#,
        options: .caseInsensitive
    )
    private static let rssAltLinkRegex = try! NSRegularExpression(
        pattern: #"<link[^>]+type\s*=\s*["']application/(?:rss|atom)\+xml["'][^>]*href\s*=\s*["']([^"']+)["']|<link[^>]+href\s*=\s*["']([^"']+)["'][^>]*type\s*=\s*["']application/(?:rss|atom)\+xml["']"#,
        options: .caseInsensitive
    )
    private static let htmlTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)

    private let session: URLSession

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 30
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        self.session = URLSession(configuration: cfg)
    }

    deinit {
        session.invalidateAndCancel()
    }

    // MARK: - Public Import & Refresh

    /// 支持输入：
    /// 1. Podcast RSS / Atom XML 地址（如 `https://feeds.example.com/podcast.xml`）
    /// 2. 含 `<link rel="alternate" type="application/rss+xml">` 的播客网页地址（自动嗅探订阅源）
    /// 3. 单条或多行直链音频 URL（`.mp3` / `.m4a` / `.aac` / `.m3u8` 等）
    /// 4. 喜马拉雅专辑链接或纯数字专辑 ID（如 `https://www.ximalaya.com/album/129777333`）
    public func importFromInput(
        _ rawInput: String,
        customTitle: String? = nil,
        xmlyClient: XmlyClient
    ) async throws -> CustomPodcastAlbum {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw XmlyError("invalid_url", "请输入有效的 RSS、音频链接或喜马拉雅专辑地址", definitive: true)
        }

        let cleanTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. 检测纯喜马拉雅数字 ID 或喜马拉雅专辑链接
        if let xmlyAlbumId = Self.extractXimalayaAlbumId(from: trimmed) {
            let page = try await xmlyClient.album(albumId: xmlyAlbumId, page: 1, pageSize: 5)
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let title = (cleanTitle?.isEmpty == false ? cleanTitle! : page.album.title)
            return CustomPodcastAlbum(
                id: "xmly-lib:\(xmlyAlbumId)",
                kind: .ximalaya,
                sourceUrl: trimmed.hasPrefix("http") ? trimmed : "https://www.ximalaya.com/album/\(xmlyAlbumId)",
                title: title.isEmpty ? "喜马拉雅专辑 \(xmlyAlbumId)" : title,
                author: page.album.artist,
                intro: page.album.intro,
                coverUrl: page.album.coverUrl,
                ximalayaAlbumId: xmlyAlbumId,
                addedAtMs: nowMs,
                updatedAtMs: nowMs,
                episodes: page.tracks
            )
        }

        // 2. 支持多行直链音频批量组成自定义专辑
        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if lines.count > 1 && lines.allSatisfy({ Self.looksLikeDirectAudioUrl($0) }) {
            return try Self.buildDirectAudioAlbum(urls: lines, customTitle: cleanTitle)
        }

        let normalizedUrl = try Self.normalizeHttpUrl(trimmed)

        // 3. 单条显式音频直链
        if Self.looksLikeDirectAudioUrl(normalizedUrl) {
            return try Self.buildDirectAudioAlbum(urls: [normalizedUrl], customTitle: cleanTitle)
        }

        // 4. 拉取远端内容：自动区分 RSS/Atom XML、音频直链响应头与网页 RSS 自动嗅探
        let (data, response) = try await fetchData(urlString: normalizedUrl)
        let contentType = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()

        if contentType.hasPrefix("audio/") || contentType.contains("mpegurl") {
            return try Self.buildDirectAudioAlbum(urls: [normalizedUrl], customTitle: cleanTitle)
        }

        if let parsed = try? Self.parseRssXml(data, sourceUrl: normalizedUrl, fallbackTitle: cleanTitle) {
            return parsed
        }

        // 若目标是普通 HTML 网页，尝试嗅探页面中的 RSS / Atom 订阅链接
        if let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
           let discoveredFeedUrl = Self.discoverRssLink(inHtml: html, baseUrlString: normalizedUrl) {
            let (feedData, _) = try await fetchData(urlString: discoveredFeedUrl)
            return try Self.parseRssXml(feedData, sourceUrl: discoveredFeedUrl, fallbackTitle: cleanTitle)
        }

        throw XmlyError("rss_parse_failed", "未能从该链接识别到有效的 RSS 播客源或音频地址，请确认链接格式", definitive: true)
    }

    public func refresh(_ album: CustomPodcastAlbum, xmlyClient: XmlyClient) async throws -> CustomPodcastAlbum {
        switch album.kind {
        case .ximalaya:
            guard let aid = album.ximalayaAlbumId else { return album }
            let page = try await xmlyClient.album(albumId: aid, page: 1, pageSize: 5)
            return CustomPodcastAlbum(
                id: album.id,
                kind: .ximalaya,
                sourceUrl: album.sourceUrl,
                title: page.album.title.isEmpty ? album.title : page.album.title,
                author: page.album.artist.isEmpty ? album.author : page.album.artist,
                intro: page.album.intro.isEmpty ? album.intro : page.album.intro,
                coverUrl: page.album.coverUrl ?? album.coverUrl,
                ximalayaAlbumId: aid,
                addedAtMs: album.addedAtMs,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                episodes: page.tracks
            )
        case .direct:
            return album
        case .rss:
            let (data, _) = try await fetchData(urlString: album.sourceUrl)
            let refreshed = try Self.parseRssXml(data, sourceUrl: album.sourceUrl, fallbackTitle: album.title)
            return CustomPodcastAlbum(
                id: album.id,
                kind: .rss,
                sourceUrl: album.sourceUrl,
                title: refreshed.title.isEmpty ? album.title : refreshed.title,
                author: refreshed.author.isEmpty ? album.author : refreshed.author,
                intro: refreshed.intro.isEmpty ? album.intro : refreshed.intro,
                coverUrl: refreshed.coverUrl ?? album.coverUrl,
                ximalayaAlbumId: nil,
                addedAtMs: album.addedAtMs,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                episodes: refreshed.episodes
            )
        }
    }

    // MARK: - Static Parsing & URL Detection (Testable Offline)

    public static func extractXimalayaAlbumId(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 5 && trimmed.count <= 18 && trimmed.allSatisfy({ $0.isNumber }) {
            return trimmed
        }
        guard trimmed.lowercased().contains("ximalaya.com") else { return nil }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        guard let m = ximalayaAlbumRegex.firstMatch(in: trimmed, range: range),
              let cap = Range(m.range(at: 1), in: trimmed) else { return nil }
        return String(trimmed[cap])
    }

    public static func looksLikeDirectAudioUrl(_ raw: String) -> Bool {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        let ext = url.pathExtension.lowercased()
        return directAudioExtensions.contains(ext)
    }

    public static func discoverRssLink(inHtml html: String, baseUrlString: String) -> String? {
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let m = rssAltLinkRegex.firstMatch(in: html, range: range) else { return nil }
        for idx in [1, 2] {
            if m.range(at: idx).location != NSNotFound,
               let cap = Range(m.range(at: idx), in: html) {
                let rawHref = String(html[cap])
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let base = URL(string: baseUrlString),
                   let resolved = URL(string: rawHref, relativeTo: base)?.absoluteURL.absoluteString {
                    return resolved
                }
            }
        }
        return nil
    }

    public static func parseDurationSeconds(_ raw: String) -> Double {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return 0 }
        if let direct = Double(clean), direct.isFinite, direct >= 0 {
            return direct
        }
        let parts = clean.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 3 {
            return max(0, parts[0] * 3600 + parts[1] * 60 + parts[2])
        }
        if parts.count == 2 {
            return max(0, parts[0] * 60 + parts[1])
        }
        return 0
    }

    public static func parseRssXml(
        _ data: Data,
        sourceUrl: String,
        fallbackTitle: String? = nil
    ) throws -> CustomPodcastAlbum {
        guard !data.isEmpty, data.count <= maxFeedBytes else {
            throw XmlyError("rss_too_large", "RSS 订阅内容为空或超出大小限制", definitive: true)
        }
        let delegate = RssXmlParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else {
            throw XmlyError("rss_invalid_xml", "RSS XML 解析失败", definitive: true)
        }

        let albumKey = "rss:\(shortHash(sourceUrl))"
        let channelTitle = (fallbackTitle?.isEmpty == false ? fallbackTitle! : delegate.channelTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = channelTitle.isEmpty ? (URL(string: sourceUrl)?.host ?? "RSS 播客节目") : channelTitle
        let channelAuthor = delegate.channelAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
        let channelCover = normalizeImageUrl(delegate.channelCover, relativeTo: sourceUrl)
        let channelIntro = stripHtml(delegate.channelDescription)

        var tracks: [Track] = []
        var seenStableKeys: [String: Int] = [:]
        let total = delegate.items.count
        for (idx, item) in delegate.items.enumerated() {
            guard let rawMediaUrl = item.audioUrl,
                  let resolvedMediaUrl = resolveAbsoluteUrl(rawMediaUrl, relativeTo: sourceUrl) else {
                continue
            }
            let baseIdentity = (item.guid?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? item.guid!.trimmingCharacters(in: .whitespacesAndNewlines)
                : resolvedMediaUrl
            let dupCount = seenStableKeys[baseIdentity, default: 0]
            seenStableKeys[baseIdentity] = dupCount + 1
            let stableSeed = dupCount == 0 ? "\(sourceUrl)|\(baseIdentity)" : "\(sourceUrl)|\(baseIdentity)#\(dupCount)"
            let epIdHash = shortHash(stableSeed)
            let epTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let epCover = normalizeImageUrl(item.coverUrl, relativeTo: sourceUrl) ?? channelCover
            let epDuration = parseDurationSeconds(item.durationRaw)
            let epIntro = stripHtml(item.summary)
            let ext = URL(string: resolvedMediaUrl)?.pathExtension.lowercased()
            let cleanExt = (ext != nil && directAudioExtensions.contains(ext!)) ? ext : "mp3"
            let pos = idx + 1
            if let track = try? Track(
                rssId: "rss:\(epIdHash)",
                title: epTitle.isEmpty ? "第 \(pos) 集" : epTitle,
                artist: item.author.isEmpty ? channelAuthor : item.author,
                album: resolvedTitle,
                albumKey: albumKey,
                streamUrl: resolvedMediaUrl,
                duration: epDuration,
                orderNo: pos,
                episode: item.episodeNumber ?? (total > 0 ? total - idx : pos),
                officialPosition: pos,
                audioExt: cleanExt,
                coverUrl: epCover,
                intro: epIntro
            ) {
                tracks.append(track)
            }
        }

        guard !tracks.isEmpty else {
            throw XmlyError("rss_empty_episodes", "该 RSS 源中未找到可播放的音频单集", definitive: true)
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return CustomPodcastAlbum(
            id: albumKey,
            kind: .rss,
            sourceUrl: sourceUrl,
            title: resolvedTitle,
            author: channelAuthor,
            intro: channelIntro,
            coverUrl: channelCover,
            ximalayaAlbumId: nil,
            addedAtMs: nowMs,
            updatedAtMs: nowMs,
            episodes: tracks
        )
    }

    public static func buildDirectAudioAlbum(urls: [String], customTitle: String?) throws -> CustomPodcastAlbum {
        let normalized = try urls.map { try normalizeHttpUrl($0) }
        guard let first = normalized.first else {
            throw XmlyError("invalid_url", "请提供有效的音频链接", definitive: true)
        }
        let albumKey = "rss:\(shortHash(normalized.joined(separator: "\n")))"
        let hostName = URL(string: first)?.host ?? "音频直链"
        let firstFilename = URL(string: first)?.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? ""
        let defaultTitle = normalized.count == 1
            ? (firstFilename.isEmpty ? hostName : firstFilename)
            : "\(hostName) 音频合集"
        let albumTitle = (customTitle?.isEmpty == false ? customTitle! : defaultTitle)

        var tracks: [Track] = []
        for (idx, mediaUrl) in normalized.enumerated() {
            let fileTitle = URL(string: mediaUrl)?.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? ""
            let ext = URL(string: mediaUrl)?.pathExtension.lowercased()
            let cleanExt = (ext != nil && directAudioExtensions.contains(ext!)) ? ext : "mp3"
            let pos = idx + 1
            let track = try Track(
                rssId: "rss:\(shortHash("\(albumKey)|\(mediaUrl)|\(idx)"))",
                title: fileTitle.isEmpty ? "音频 \(pos)" : fileTitle,
                artist: hostName,
                album: albumTitle,
                albumKey: albumKey,
                streamUrl: mediaUrl,
                duration: 0,
                orderNo: pos,
                episode: pos,
                officialPosition: pos,
                audioExt: cleanExt
            )
            tracks.append(track)
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        return CustomPodcastAlbum(
            id: albumKey,
            kind: .direct,
            sourceUrl: first,
            title: albumTitle,
            author: hostName,
            intro: "通过 URL 直接导入的音频节目（共 \(tracks.count) 集）",
            coverUrl: nil,
            ximalayaAlbumId: nil,
            addedAtMs: nowMs,
            updatedAtMs: nowMs,
            episodes: tracks
        )
    }

    // MARK: - Networking & Helpers

    private func fetchData(urlString: String) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: urlString) else {
            throw XmlyError("invalid_url", "URL 格式无效", definitive: true)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(XmlyUserAgent.mobileWeb, forHTTPHeaderField: "User-Agent")
        req.setValue("application/rss+xml, application/xml, text/xml, text/html;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw XmlyError("network", "网络响应无效")
        }
        guard (200...299).contains(http.statusCode) else {
            throw XmlyError("http_error", "链接访问失败（HTTP \(http.statusCode)）")
        }
        guard data.count <= Self.maxFeedBytes else {
            throw XmlyError("rss_too_large", "订阅源内容过大")
        }
        return (data, http)
    }

    private static func normalizeHttpUrl(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            withScheme = trimmed
        } else if trimmed.hasPrefix("feed://") {
            withScheme = "https://" + trimmed.dropFirst("feed://".count)
        } else if trimmed.hasPrefix("podcast://") {
            withScheme = "https://" + trimmed.dropFirst("podcast://".count)
        } else if trimmed.contains(".") && !trimmed.contains(" ") {
            withScheme = "https://" + trimmed
        } else {
            throw XmlyError("invalid_url", "请输入以 http:// 或 https:// 开头的有效地址", definitive: true)
        }
        return try XmlyIdentifiers.mediaUri(withScheme)
    }

    private static func resolveAbsoluteUrl(_ raw: String, relativeTo base: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = try? XmlyIdentifiers.mediaUri(trimmed) { return direct }
        if let baseUrl = URL(string: base),
           let resolved = URL(string: trimmed, relativeTo: baseUrl)?.absoluteURL.absoluteString,
           let valid = try? XmlyIdentifiers.mediaUri(resolved) {
            return valid
        }
        return nil
    }

    private static func normalizeImageUrl(_ raw: String?, relativeTo base: String) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.hasPrefix("//") ? "https:" + trimmed : trimmed
        return resolveAbsoluteUrl(normalized, relativeTo: base)
    }

    private static func stripHtml(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return htmlTagRegex.stringByReplacingMatches(in: trimmed, range: range, withTemplate: "")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func shortHash(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Native Foundation XMLParser Delegate (RSS 2.0 + iTunes + Atom)

private final class RssXmlParserDelegate: NSObject, XMLParserDelegate {
    struct ParsedItem {
        var title: String = ""
        var author: String = ""
        var summary: String = ""
        var audioUrl: String?
        var coverUrl: String?
        var durationRaw: String = ""
        var guid: String?
        var episodeNumber: Int?
    }

    var channelTitle: String = ""
    var channelAuthor: String = ""
    var channelDescription: String = ""
    var channelCover: String?
    var items: [ParsedItem] = []

    private var insideItem = false
    private var insideChannelImage = false
    private var insideAuthor = false
    private var currentElement = ""
    private var textBuffer = ""
    private var currentItem = ParsedItem()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = elementName.lowercased()
        currentElement = tag
        textBuffer = ""

        if tag == "item" || tag == "entry" {
            insideItem = true
            currentItem = ParsedItem()
            return
        }
        if !insideItem && tag == "image" {
            insideChannelImage = true
            return
        }
        if tag == "author" {
            insideAuthor = true
            return
        }

        // <itunes:image href="...">
        if tag == "itunes:image" {
            if let href = attributeDict["href"], !href.isEmpty {
                if insideItem {
                    if currentItem.coverUrl == nil { currentItem.coverUrl = href }
                } else {
                    if channelCover == nil { channelCover = href }
                }
            }
            return
        }

        // <enclosure url="..." type="audio/..."> / <media:content url="..."> / Atom <link rel="enclosure" href="...">
        if insideItem {
            if tag == "enclosure" || tag == "media:content" {
                let url = attributeDict["url"] ?? ""
                let type = (attributeDict["type"] ?? "").lowercased()
                let isAudio = type.isEmpty || type.hasPrefix("audio/") || type.contains("mpeg") || type.contains("mp4") || RssPodcastClient.looksLikeDirectAudioUrl(url)
                if isAudio, !url.isEmpty, currentItem.audioUrl == nil {
                    currentItem.audioUrl = url
                }
            } else if tag == "link" {
                let rel = (attributeDict["rel"] ?? "").lowercased()
                let type = (attributeDict["type"] ?? "").lowercased()
                let href = attributeDict["href"] ?? ""
                if (rel == "enclosure" || type.hasPrefix("audio/")), !href.isEmpty, currentItem.audioUrl == nil {
                    currentItem.audioUrl = href
                }
            } else if tag == "media:thumbnail", let url = attributeDict["url"], !url.isEmpty {
                if currentItem.coverUrl == nil { currentItem.coverUrl = url }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            textBuffer += str
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if insideItem {
            switch tag {
            case "item", "entry":
                insideItem = false
                if currentItem.audioUrl != nil {
                    items.append(currentItem)
                }
            case "title":
                if currentItem.title.isEmpty && !text.isEmpty { currentItem.title = text }
            case "itunes:author", "author", "dc:creator":
                if tag == "author" { insideAuthor = false }
                if currentItem.author.isEmpty && !text.isEmpty { currentItem.author = text }
            case "name":
                if insideAuthor && currentItem.author.isEmpty && !text.isEmpty { currentItem.author = text }
            case "itunes:duration":
                if currentItem.durationRaw.isEmpty && !text.isEmpty { currentItem.durationRaw = text }
            case "guid", "id":
                if currentItem.guid == nil && !text.isEmpty { currentItem.guid = text }
            case "itunes:episode":
                if currentItem.episodeNumber == nil, let n = Int(text), n > 0 { currentItem.episodeNumber = n }
            case "itunes:summary", "description", "summary", "content:encoded":
                if currentItem.summary.isEmpty && !text.isEmpty { currentItem.summary = text }
            default:
                break
            }
        } else if insideChannelImage {
            if tag == "url", !text.isEmpty, channelCover == nil {
                channelCover = text
            } else if tag == "image" {
                insideChannelImage = false
            }
        } else {
            switch tag {
            case "title":
                if channelTitle.isEmpty && !text.isEmpty { channelTitle = text }
            case "itunes:author", "author", "dc:creator", "managingeditor":
                if tag == "author" { insideAuthor = false }
                if channelAuthor.isEmpty && !text.isEmpty { channelAuthor = text }
            case "name":
                if insideAuthor && channelAuthor.isEmpty && !text.isEmpty { channelAuthor = text }
            case "description", "subtitle", "itunes:summary":
                if channelDescription.isEmpty && !text.isEmpty { channelDescription = text }
            case "icon", "logo":
                if channelCover == nil && !text.isEmpty { channelCover = text }
            default:
                break
            }
        }
        textBuffer = ""
    }
}
