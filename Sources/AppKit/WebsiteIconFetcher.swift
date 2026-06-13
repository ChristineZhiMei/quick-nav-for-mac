/**
 @SkillID QuickNavWebsiteIconFetcher
 @Description 从用户填写的网址直接解析并缓存网站图标，供自定义 URL 菜单复用。
 @Capabilities 规范化 URL、按 host 命中缓存、解析 HTML icon link、下载 favicon、裁剪为方形 PNG。
 @LastUpdatedBy Codex
 */
import AppKit
import Foundation

/// 网站图标获取器。它不依赖第三方 favicon 服务，只访问用户输入 URL 对应的网站。
enum WebsiteIconFetcher {
    private static let timeout: TimeInterval = 8
    private static let outputSize = 256

    /**
     @name fetchIconPath
     @description 获取某个链接所属网站的图标；成功返回本地缓存路径，失败抛出可展示给用户的错误。
     */
    static func fetchIconPath(for rawURL: String) async throws -> String {
        let pageURL = try normalizedPageURL(from: rawURL)
        guard let host = pageURL.host?.lowercased(), !host.isEmpty else {
            throw WebsiteIconFetchError.invalidURL
        }

        let cachedURL = try cachedIconURL(for: host)
        if FileManager.default.fileExists(atPath: cachedURL.path) {
            return cachedURL.path
        }

        let candidates = try await iconCandidates(for: pageURL)
        for candidate in candidates {
            if let imageData = try? await downloadData(from: candidate),
               let pngData = await imagePNGData(from: imageData) {
                try pngData.write(to: cachedURL, options: .atomic)
                return cachedURL.path
            }
        }

        throw WebsiteIconFetchError.iconNotFound
    }

    /// URL 输入允许省略协议；这里统一补成 https，和菜单执行前的 URL 规范化保持一致。
    private static func normalizedPageURL(from rawURL: String) throws -> URL {
        var value = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw WebsiteIconFetchError.invalidURL
        }
        if !value.contains("://") {
            value = "https://\(value)"
        }
        guard let url = URL(string: value), url.host?.isEmpty == false else {
            throw WebsiteIconFetchError.invalidURL
        }
        return url
    }

    /// 候选顺序：HTML 声明优先，然后回退到站点根目录常见 favicon 路径。
    private static func iconCandidates(for pageURL: URL) async throws -> [URL] {
        var candidates: [URL] = []

        if let htmlData = try? await downloadData(from: pageURL),
           let html = String(data: htmlData, encoding: .utf8) ?? String(data: htmlData, encoding: .ascii) {
            candidates.append(contentsOf: parseIconLinks(from: html, baseURL: pageURL))
        }

        if let rootURL = rootURL(for: pageURL) {
            candidates.append(rootURL.appendingPathComponent("favicon.ico"))
            candidates.append(rootURL.appendingPathComponent("apple-touch-icon.png"))
        }

        return uniqueURLs(candidates)
    }

    /// 用轻量正则解析 `<link rel="icon"... href="...">`。不做完整 HTML 解析，避免引入额外依赖。
    private static func parseIconLinks(from html: String, baseURL: URL) -> [URL] {
        let pattern = #"<link\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        return regex.matches(in: html, range: range).compactMap { match in
            guard let tagRange = Range(match.range, in: html) else { return nil }
            let tag = String(html[tagRange])
            guard attribute("rel", in: tag)?.lowercased().contains("icon") == true,
                  let href = attribute("href", in: tag),
                  let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else {
                return nil
            }
            return url
        }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"\#(name)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..<tag.endIndex, in: tag)),
              let valueRange = Range(match.range(at: 1), in: tag) else {
            return nil
        }
        return String(tag[valueRange])
    }

    private static func rootURL(for url: URL) -> URL? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = url.port
        components.path = "/"
        return components.url
    }

    private static func downloadData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("QuickNav/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse,
           !(200..<300).contains(httpResponse.statusCode) {
            throw WebsiteIconFetchError.downloadFailed
        }
        return data
    }

    private static func cachedIconURL(for host: String) throws -> URL {
        let directoryURL = try cacheDirectoryURL()
        return directoryURL.appendingPathComponent("\(safeCacheKey(for: host)).png")
    }

    private static func cacheDirectoryURL() throws -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let directoryURL = baseURL.appendingPathComponent("QuickNav", isDirectory: true)
            .appendingPathComponent("Icons", isDirectory: true)
            .appendingPathComponent("Website", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    private static func safeCacheKey(for host: String) -> String {
        host.map { character in
            character.isLetter || character.isNumber || character == "." || character == "-" ? character : "-"
        }.reduce(into: "") { $0.append($1) }
    }

    private static func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            let key = url.absoluteString
            guard !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    /// 网站图标来源尺寸不固定，缓存前统一做 aspect-fill 方形 PNG。
    @MainActor
    private static func imagePNGData(from data: Data) -> Data? {
        guard let image = NSImage(data: data) else {
            return nil
        }
        return squarePNGData(from: image)
    }

    /// 网站图标来源尺寸不固定，缓存前统一做 aspect-fill 方形 PNG。
    private static func squarePNGData(from image: NSImage) -> Data? {
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: outputSize,
            pixelsHigh: outputSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: outputSize, height: outputSize).fill()

        let scale = max(CGFloat(outputSize) / max(image.size.width, 1), CGFloat(outputSize) / max(image.size.height, 1))
        let drawSize = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = NSRect(
            x: (CGFloat(outputSize) - drawSize.width) / 2,
            y: (CGFloat(outputSize) - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        return representation.representation(using: .png, properties: [:])
    }
}

enum WebsiteIconFetchError: LocalizedError {
    case invalidURL
    case downloadFailed
    case iconNotFound

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL 无效"
        case .downloadFailed:
            return "网站图标下载失败"
        case .iconNotFound:
            return "未找到可用的网站图标"
        }
    }
}
